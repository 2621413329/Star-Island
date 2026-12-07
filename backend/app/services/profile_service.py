import uuid
from datetime import date, datetime, timedelta, timezone
from math import pow
from pathlib import Path
from types import SimpleNamespace

from loguru import logger
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm.attributes import flag_modified

from app.exceptions.business import BusinessException
from app.config.story_island_buildings import story_island_building_type
from app.models.daily_mood_report import DailyMoodReport
from app.models.profile import DailyMoment, UserProfile
from app.models.story_island import StoryIsland, StoryIslandTask
from app.models.user import User
from app.models.user_growth_state import UserGrowthState
from app.repositories.daily_mood_report_repository import DailyMoodReportRepository
from app.repositories.growth_tag_repository import GrowthTagRepository
from app.repositories.profile_repository import DailyMomentRepository, ProfileRepository
from app.repositories.story_island_repository import StoryIslandRepository
from app.repositories.user_xp_grant_repository import UserXpGrantRepository
from app.repositories.user_building_unlock_repository import UserBuildingUnlockRepository
from app.repositories.user_growth_state_repository import UserGrowthStateRepository
from app.repositories.user_membership_repository import UserMembershipRepository
from app.repositories.user_repository import UserRepository
from app.schemas.profile import (
    DailyMomentCreate,
    DailyMomentUpdate,
    DailyMomentStoryIslandUpdate,
    DailyMoodReportUpload,
    ProfileCompanionUpdate,
    ProfileCompanionRoleUpdate,
    ProfileGenderUpdate,
    ProfileMoodUpdate,
    ProfileNicknameUpdate,
    ProfileAppPreferencesUpdate,
    ProfileRead,
    DailyMomentTagsUpdate,
    StoryIslandCreate,
    StoryIslandRead,
    StoryIslandTaskCreate,
    StoryIslandTaskRead,
    StoryIslandTaskUpdate,
    StoryIslandUpdate,
)
from app.core.moment_content import CONTENT_TYPE_TEXT, CONTENT_TYPE_VOICE, get_story_content, is_voice_moment
from app.services.companion_scene_service import CompanionSceneService
from app.services.companion_action_ai_service import CompanionActionAIService
from app.core.companion_prop_labels import ensure_visual_prop_label
from app.core.companion_roles import (
    COMPANION_ROLE_SEEDS,
    display_name_for_role,
    is_valid_companion_role_id,
    is_premium_companion_role_id,
    migrate_gender_to_role_id,
    render_key_for_role,
    resolve_companion_role_id,
)
from app.services.daily_mood_report_service import DailyMoodReportService
from app.core.member_constants import MembershipStatus
from app.services.mood_period_summary_service import MoodPeriodSummaryService
from app.services.growth_observation_analysis_service import (
    DISCLAIMER,
    GrowthObservationAnalysisService,
)
from app.services.building_unlock_service import BuildingUnlockService
from app.services.moment_analysis_service import MomentAnalysisService
from app.services.moment_photo_service import MomentPhotoService
from app.services.moment_voice_service import MomentVoiceService
from app.services.moment_voice_pipeline import schedule_voice_transcription
from app.services.moment_transcription_service import MomentTranscriptionService
from app.services.growth_points_service import GrowthPointsService, aggregate_emotion_fragments, LEVEL_UNLOCKS
from app.schemas.growth import BuildingUnlockRead, EmotionFragmentSummaryRead, GrowthSummaryRead

USER_CONCERN_LABEL = {
    "normal": "今天还不错",
    "watch": "可以慢慢来",
    "urgent": "小星会一直陪着你",
}

CATEGORY_DISPLAY_LABELS = {
    "work": "工作",
    "study": "学业",
    "health": "健康",
    "social": "人际",
    "life": "生活",
    "creation": "创作",
    "finance": "财富",
    "achievement": "成就",
    "emotion": "情感",
    "inspiration": "灵感",
    "milestone": "重要事件",
}

STORY_ISLAND_DEFAULT_NAMES = {
    "work": "工作岛",
    "study": "学习岛",
    "health": "健康岛",
    "social": "人际岛",
    "life": "生活岛",
    "creation": "创造岛",
    "finance": "财富岛",
    "achievement": "成就岛",
    "emotion": "情感岛",
    "inspiration": "灵感岛",
    "milestone": "重要事件岛",
}


def default_story_island_name(category_id: str, label: str) -> str:
    return STORY_ISLAND_DEFAULT_NAMES.get(category_id, f"{label}岛")

STORY_ISLAND_SIZE_TARGETS = {
    "small": 10 * 30,
    "medium": 30 * 30,
    "large": 90 * 30,
}

# 小岛满级 Lv4，中岛 Lv7，大岛 Lv10。
STORY_ISLAND_SIZE_MAX_LEVELS = {
    "small": 4,
    "medium": 7,
    "large": 10,
}

STORY_ISLAND_DAILY_TASK_GROWTH_CAP = 15
USER_DAILY_MAIN_TASK_XP_CAP = 15
STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP = 50
USER_DAILY_MOMENT_XP_CAP = 20
STORY_ISLAND_TASK_GROWTH_DELTA = 5
STORY_ISLAND_MOMENT_GROWTH_DELTA = 10
XP_SOURCE_MAIN_TASK = "main_island_task"
XP_SOURCE_MOMENT = "moment_placement"

# 首级门槛仍是 30。每条辅岛日常 +10，当天最多 50；后续级距按尺寸均分到 growth_target。
STORY_ISLAND_GROWTH_PER_LEVEL = 30
STORY_ISLAND_MAX_LEVEL_GROWTH = STORY_ISLAND_SIZE_TARGETS["large"]

STORY_ISLAND_RING_BY_LEVEL = {
    1: "outer",
    2: "outer",
    3: "outer",
    4: "middle",
    5: "middle",
    6: "middle",
    7: "inner",
    8: "inner",
    9: "inner",
    10: "center",
}


class ProfileService:
    def __init__(
        self,
        profile_repo: ProfileRepository,
        moment_repo: DailyMomentRepository,
        scene_service: CompanionSceneService | None = None,
        mood_report_service: DailyMoodReportService | None = None,
        mood_report_repo: DailyMoodReportRepository | None = None,
        growth_state_repo: UserGrowthStateRepository | None = None,
        building_unlock_repo: UserBuildingUnlockRepository | None = None,
        growth_tag_repo: GrowthTagRepository | None = None,
        story_island_repo: StoryIslandRepository | None = None,
        user_xp_grant_repo: UserXpGrantRepository | None = None,
        membership_repo: UserMembershipRepository | None = None,
        user_repo: UserRepository | None = None,
    ):
        self.profile_repo = profile_repo
        self.moment_repo = moment_repo
        self.user_repo = user_repo
        self.scene_service = scene_service or CompanionSceneService()
        self.mood_report_service = mood_report_service or DailyMoodReportService()
        self.mood_period_summary_service = MoodPeriodSummaryService()
        self.mood_report_repo = mood_report_repo
        self.observation_svc = GrowthObservationAnalysisService()
        self.growth_state_repo = growth_state_repo
        self.building_unlock_repo = building_unlock_repo
        self.story_island_repo = story_island_repo
        self.xp_grant_repo = user_xp_grant_repo
        self.membership_repo = membership_repo
        self.growth_points = GrowthPointsService()
        self.building_unlock_service = (
            BuildingUnlockService(building_unlock_repo) if building_unlock_repo else None
        )
        self.growth_tag_repo = growth_tag_repo
        self.moment_analysis = MomentAnalysisService()
        self.companion_action = CompanionActionAIService()
        self.moment_photos = MomentPhotoService()
        self.moment_voice = MomentVoiceService()

    async def ensure_profile(self, user: User) -> UserProfile:
        profile = await self.profile_repo.get_by_user_id(user.id)
        if profile:
            return profile
        profile = UserProfile(user_id=user.id, onboarding_completed=False)
        return await self.profile_repo.create(profile)

    async def get_profile(self, user_id: uuid.UUID) -> UserProfile:
        profile = await self.profile_repo.get_by_user_id(user_id)
        if not profile:
            raise BusinessException("用户资料不存在", 404)
        return profile

    async def _resolve_nickname(self, user_id: uuid.UUID) -> str | None:
        if self.user_repo is None:
            return None
        user = await self.user_repo.get_by_id(user_id)
        if not user:
            return None
        nick = (user.nickname or "").strip()
        return nick or None

    async def _build_companion_scene(
        self,
        user_id: uuid.UUID,
        profile: UserProfile,
        *,
        emotion_tag: str,
        event_tags: list[str],
        note: str | None,
    ) -> dict:
        base = self.scene_service.build(
            companion_style=profile.companion_style or "chibi",
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=note,
        )
        return self.companion_action.build_for_mood(
            companion_style=profile.companion_style or "chibi",
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=note,
            base_scene=base,
        )

    async def to_profile_read(self, profile: UserProfile, user: User | None = None) -> ProfileRead:
        nickname: str | None = user.display_name if user is not None else None
        growth_read: GrowthSummaryRead | None = None
        fragment_read: EmotionFragmentSummaryRead | None = None
        if self.growth_state_repo:
            state = await self.growth_state_repo.get_by_user_id(profile.user_id)
            if state is None:
                state = await self.refresh_growth_state(profile.user_id)
            if state:
                growth_read = self._growth_state_to_read(state)
                fragment_read = EmotionFragmentSummaryRead(
                    total_count=state.emotion_fragment_count,
                    totals=dict(state.emotion_totals or {}),
                )
        return ProfileRead(
            user_id=profile.user_id,
            nickname=nickname,
            gender=render_key_for_role(profile.companion_role_id) or profile.gender,
            companion_role_id=profile.companion_role_id,
            companion_style=profile.companion_style,
            today_mood=profile.today_mood,
            onboarding_completed=profile.onboarding_completed,
            app_preferences=dict(profile.app_preferences or {}),
            created_at=profile.created_at,
            updated_at=profile.updated_at,
            growth=growth_read,
            emotion_fragments=fragment_read,
        )

    async def update_nickname(self, user: User, payload: ProfileNicknameUpdate) -> UserProfile:
        if self.user_repo is None:
            raise BusinessException("用户服务未配置", 500)
        profile = await self.get_profile(user.id)
        old_nickname = (user.nickname or "").strip()
        user.nickname = payload.nickname
        await self.user_repo.save(user)
        await self._migrate_dialogue_nickname_templates(user.id, old_nickname)
        return profile

    async def _migrate_dialogue_nickname_templates(
        self, user_id: uuid.UUID, old_nickname: str
    ) -> None:
        if not old_nickname:
            return
        from app.core.companion_dialogue import normalize_dialogue_templates

        moments = await self.moment_repo.list_by_user(user_id)
        for moment in moments:
            visual = dict(moment.visual_payload or {})
            raw_lines = visual.get("story_summary_lines")
            if not isinstance(raw_lines, list) or not raw_lines:
                continue
            original = [str(line) for line in raw_lines]
            migrated = normalize_dialogue_templates(
                original,
                legacy_nickname=old_nickname,
            )
            if migrated == original:
                continue
            visual["story_summary_lines"] = migrated
            moment.visual_payload = visual
            await self.moment_repo.save(moment)

    async def update_companion_role(
        self, user_id: uuid.UUID, payload: ProfileCompanionRoleUpdate
    ) -> UserProfile:
        role_id = payload.companion_role_id.strip()
        if not is_valid_companion_role_id(role_id):
            raise BusinessException("无效的角色 id", 400)
        if is_premium_companion_role_id(role_id) and not await self._user_is_vip(user_id):
            raise BusinessException("该角色为屿之迹会员专属", 403)
        profile = await self.get_profile(user_id)
        profile.companion_role_id = role_id
        if not profile.onboarding_completed:
            profile.companion_style = profile.companion_style or "chibi"
            profile.onboarding_completed = True
        return await self.profile_repo.save(profile)

    async def _user_is_vip(self, user_id: uuid.UUID) -> bool:
        if self.membership_repo is None:
            return False
        membership = await self.membership_repo.get_by_user_id(user_id)
        if membership is None or membership.status != MembershipStatus.ACTIVE:
            return False
        return membership.end_time is None or membership.end_time > datetime.now(timezone.utc)

    async def update_gender(self, user_id: uuid.UUID, payload: ProfileGenderUpdate) -> UserProfile:
        role_id = migrate_gender_to_role_id(payload.gender)
        if not role_id:
            raise BusinessException("无效的角色选择", 400)
        return await self.update_companion_role(
            user_id, ProfileCompanionRoleUpdate(companion_role_id=role_id)
        )

    @staticmethod
    def list_companion_roles() -> list[dict]:
        return [
            {
                "id": item["id"],
                "display_name": item["display_name"],
                "render_key": item["render_key"],
            }
            for item in sorted(COMPANION_ROLE_SEEDS, key=lambda x: x["sort_order"])
            if item.get("is_active", True)
        ]

    async def update_companion(self, user_id: uuid.UUID, payload: ProfileCompanionUpdate) -> UserProfile:
        profile = await self.get_profile(user_id)
        profile.companion_style = payload.companion_style
        return await self.profile_repo.save(profile)

    async def update_mood(self, user_id: uuid.UUID, payload: ProfileMoodUpdate) -> UserProfile:
        profile = await self.get_profile(user_id)
        profile.today_mood = payload.today_mood
        profile = await self.profile_repo.save(profile)
        try:
            await self.refresh_growth_state(user_id)
        except Exception:
            # 心情已经提交。成长值刷新失败不能让客户端以为这次修改没写上。
            logger.exception(
                "growth refresh after mood update failed user_id={}",
                user_id,
            )
            await self.profile_repo.db.rollback()
        return profile

    async def complete_onboarding(self, user_id: uuid.UUID) -> UserProfile:
        profile = await self.get_profile(user_id)
        if not resolve_companion_role_id(
            companion_role_id=profile.companion_role_id,
            legacy_gender=profile.gender,
        ) or not profile.companion_style or not profile.today_mood:
            raise BusinessException("请先完成角色、伙伴形象与今日心情选择", 400)
        profile.onboarding_completed = True
        return await self.profile_repo.save(profile)

    async def update_app_preferences(
        self, user_id: uuid.UUID, payload: ProfileAppPreferencesUpdate
    ) -> UserProfile:
        profile = await self.get_profile(user_id)
        prefs = dict(profile.app_preferences or {})
        data = payload.model_dump(exclude_unset=True)
        prefs.update(data)
        profile.app_preferences = prefs
        return await self.profile_repo.save(profile)

    async def ensure_default_story_islands(self, user_id: uuid.UUID) -> list[StoryIsland]:
        if not self.story_island_repo:
            return []
        await self.story_island_repo.ensure_default_categories()
        categories = await self.story_island_repo.list_categories()
        for category in categories:
            existing = await self.story_island_repo.list_by_user_and_category(
                user_id,
                category.id,
                include_archived=True,
            )
            # 主岛挂在生活分类下，不能把它当成已经有生活岛。
            if self._prefer_story_island(existing) is not None:
                continue
            await self.story_island_repo.save(
                StoryIsland(
                    user_id=user_id,
                    category_id=category.id,
                    name=default_story_island_name(category.id, category.label),
                    sort_order=10,
                    size_kind="large",
                    background_config={},
                )
            )
        return await self.story_island_repo.list_by_user(user_id)

    async def list_story_island_groups(self, user_id: uuid.UUID) -> list[dict]:
        if not self.story_island_repo:
            return []
        await self.ensure_default_story_islands(user_id)
        categories = await self.story_island_repo.list_categories()
        profile = await self.get_profile(user_id)
        category_order = (profile.app_preferences or {}).get(
            "story_island_category_order"
        )
        if isinstance(category_order, list):
            categories = self._sort_story_island_categories(
                categories,
                [str(item) for item in category_order if item],
            )
        islands = await self.story_island_repo.list_by_user(user_id)
        counts = await self.story_island_repo.count_moments_by_island(user_id)
        dominant_moods = await self.story_island_repo.dominant_mood_by_island(user_id)
        active_dates = await self.story_island_repo.task_completion_dates_by_island(user_id)
        today_tasks = await self.story_island_repo.list_today_tasks_by_island(user_id, date.today())
        by_category: dict[str, list[StoryIslandRead]] = {}
        for island in islands:
            if island.is_archived:
                continue
            if self._is_growth_main_island(island):
                continue
            island_active_dates = active_dates.get(island.id, [])
            growth_target = self._story_island_growth_target(island.size_kind)
            unlocked = [
                unlock.decor_id
                for unlock in sorted(island.decor_unlocks, key=lambda item: item.unlock_order)
            ]
            by_category.setdefault(island.category_id, []).append(
                StoryIslandRead(
                    id=island.id,
                    category_id=island.category_id,
                    name=island.name,
                    sort_order=island.sort_order,
                    cover_image_key=island.cover_image_key,
                    background_config=dict(island.background_config or {}),
                    story_count=counts.get(island.id, 0),
                    dominant_mood=dominant_moods.get(island.id),
                    active_days=len(island_active_dates),
                    current_level=self._side_island_level(
                        island.size_kind,
                        island.growth_value,
                    ),
                    size_kind=island.size_kind,
                    growth_value=island.growth_value,
                    growth_target=growth_target,
                    progression_plan=self._story_island_progression_plan(
                        island.category_id,
                        island.size_kind,
                        island.growth_value,
                        island_active_dates,
                    ),
                    unlocked_decor_ids=unlocked,
                    today_tasks=self._story_island_task_reads(today_tasks.get(island.id, [])),
                    is_archived=island.is_archived,
                    created_at=island.created_at,
                    updated_at=island.updated_at,
                )
            )
        return [
            {
                "id": category.id,
                "label": CATEGORY_DISPLAY_LABELS.get(category.id, category.label),
                "icon": category.icon,
                "color": category.color,
                "sort_order": category.sort_order,
                "islands": by_category.get(category.id, []),
            }
            for category in categories
        ]

    @staticmethod
    def _is_growth_main_island(island: StoryIsland) -> bool:
        return StoryIslandRepository.is_growth_main_island(island)

    async def get_growth_main_island(self, user_id: uuid.UUID) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.ensure_growth_main_island(user_id)
        return await self._story_island_read(user_id, island, rewards_user_growth=True)

    async def create_story_island(self, user_id: uuid.UUID, payload: StoryIslandCreate) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        await self.story_island_repo.ensure_default_categories()
        categories = await self.story_island_repo.list_categories()
        if payload.category_id not in {category.id for category in categories}:
            raise BusinessException("无效的标签分类", 400)
        sort_order = await self.story_island_repo.max_sort_order(user_id, payload.category_id) + 10
        island = await self.story_island_repo.save(
            StoryIsland(
                user_id=user_id,
                category_id=payload.category_id,
                name=payload.name,
                sort_order=sort_order,
                size_kind=payload.size_kind,
                cover_image_key=payload.cover_image_key,
                background_config=payload.background_config or {},
            )
        )
        growth_target = self._story_island_growth_target(island.size_kind)
        return StoryIslandRead(
            id=island.id,
            category_id=island.category_id,
            name=island.name,
            sort_order=island.sort_order,
            size_kind=island.size_kind,
            growth_value=island.growth_value,
            growth_target=growth_target,
            cover_image_key=island.cover_image_key,
            background_config=dict(island.background_config or {}),
            story_count=0,
            dominant_mood=None,
            active_days=0,
            current_level=self._side_island_level(
                island.size_kind,
                island.growth_value,
            ),
            progression_plan=self._story_island_progression_plan(
                island.category_id,
                island.size_kind,
                island.growth_value,
                [],
            ),
            unlocked_decor_ids=[],
            today_tasks=[],
            is_archived=island.is_archived,
            created_at=island.created_at,
            updated_at=island.updated_at,
        )

    async def update_story_island(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        payload: StoryIslandUpdate,
    ) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        if not island:
            raise BusinessException("岛屿不存在或无权修改", 404)
        data = payload.model_dump(exclude_unset=True)
        if "name" in data and data["name"] is not None:
            island.name = data["name"]
        if "sort_order" in data and data["sort_order"] is not None:
            island.sort_order = data["sort_order"]
        if "size_kind" in data and data["size_kind"] is not None:
            # 仅重算显示等级；不触发拍立得同步/删除。
            island.size_kind = data["size_kind"]
        if "cover_image_key" in data:
            island.cover_image_key = data["cover_image_key"]
        if "background_config" in data and data["background_config"] is not None:
            island.background_config = data["background_config"]
        if "is_archived" in data and data["is_archived"] is not None:
            island.is_archived = data["is_archived"]
        saved = await self.story_island_repo.save(island)
        counts = await self.story_island_repo.count_moments_by_island(user_id)
        dominant_moods = await self.story_island_repo.dominant_mood_by_island(user_id)
        active_dates = await self.story_island_repo.task_completion_dates_by_island(user_id)
        today_tasks = await self.story_island_repo.list_today_tasks_by_island(user_id, date.today())
        dates = active_dates.get(saved.id, [])
        growth_target = self._story_island_growth_target(saved.size_kind)
        return StoryIslandRead(
            id=saved.id,
            category_id=saved.category_id,
            name=saved.name,
            sort_order=saved.sort_order,
            size_kind=saved.size_kind,
            growth_value=saved.growth_value,
            growth_target=growth_target,
            cover_image_key=saved.cover_image_key,
            background_config=dict(saved.background_config or {}),
            story_count=counts.get(saved.id, 0),
            dominant_mood=dominant_moods.get(saved.id),
            active_days=len(dates),
            current_level=self._side_island_level(
                saved.size_kind,
                saved.growth_value,
            )
            if not self._is_growth_main_island(saved)
            else self._story_island_current_level(
                saved.size_kind,
                saved.growth_value,
            ),
            progression_plan=self._story_island_progression_plan(
                saved.category_id,
                saved.size_kind,
                saved.growth_value,
                dates,
            ),
            unlocked_decor_ids=[],
            today_tasks=self._story_island_task_reads(today_tasks.get(saved.id, [])),
            is_archived=saved.is_archived,
            created_at=saved.created_at,
            updated_at=saved.updated_at,
        )

    @staticmethod
    def _stamp_moment_story_island(moment: DailyMoment, island: StoryIsland) -> None:
        visual = dict(moment.visual_payload or {})
        visual["story_island_id"] = str(island.id)
        visual["story_island_name"] = island.name
        visual["story_island_category_id"] = island.category_id
        moment.visual_payload = visual
        flag_modified(moment, "visual_payload")

    async def assign_moment_story_island(
        self,
        user_id: uuid.UUID,
        moment_id: uuid.UUID,
        payload: DailyMomentStoryIslandUpdate,
    ) -> DailyMoment:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        island = await self.story_island_repo.get_by_id_and_user(payload.story_island_id, user_id)
        if not island or island.is_archived:
            raise BusinessException("岛屿不存在或不可用", 404)
        previous_island_id = moment.story_island_id
        moment.story_island_id = island.id
        self._stamp_moment_story_island(moment, island)
        saved = await self.moment_repo.save(moment)
        await self._apply_moment_user_xp_grant(
            user_id,
            moment=saved,
            previous_island_id=previous_island_id,
            new_island_id=island.id,
        )
        # 成长值回写会再存一次日常，这里把目标岛再写回去，避免详情读到旧岛名。
        saved.story_island_id = island.id
        self._stamp_moment_story_island(saved, island)
        return await self.moment_repo.save(saved)

    async def create_story_island_task(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        payload: StoryIslandTaskCreate,
    ) -> StoryIslandTaskRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        if not island or island.is_archived:
            raise BusinessException("岛屿不存在或不可用", 404)
        sort_order = await self.story_island_repo.max_task_sort_order(island.id) + 10
        task = await self.story_island_repo.save_task(
            StoryIslandTask(
                user_id=user_id,
                island_id=island.id,
                title=payload.title,
                is_daily=payload.is_daily,
                sort_order=sort_order,
            )
        )
        return StoryIslandTaskRead(
            id=task.id,
            island_id=task.island_id,
            title=task.title,
            is_daily=task.is_daily,
            sort_order=task.sort_order,
            completed_today=False,
            completed_on=None,
            growth_delta=STORY_ISLAND_TASK_GROWTH_DELTA,
            created_at=task.created_at,
            updated_at=task.updated_at,
        )

    async def update_story_island_task(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        task_id: uuid.UUID,
        payload: StoryIslandTaskUpdate,
    ) -> StoryIslandTaskRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        task = await self.story_island_repo.get_task_by_id_and_user(task_id, user_id)
        if not island or not task or task.island_id != island.id:
            raise BusinessException("任务不存在或无权修改", 404)
        data = payload.model_dump(exclude_unset=True)
        if "title" in data and data["title"] is not None:
            task.title = data["title"]
        if "is_daily" in data and data["is_daily"] is not None:
            task.is_daily = data["is_daily"]
        if "sort_order" in data and data["sort_order"] is not None:
            task.sort_order = data["sort_order"]
        if "is_archived" in data and data["is_archived"] is not None:
            task.is_archived = data["is_archived"]
        saved = await self.story_island_repo.save_task(task)
        today_tasks = await self.story_island_repo.list_today_tasks_by_island(user_id, date.today())
        for item in self._story_island_task_reads(today_tasks.get(island.id, [])):
            if item.id == saved.id:
                return item
        return StoryIslandTaskRead(
            id=saved.id,
            island_id=saved.island_id,
            title=saved.title,
            is_daily=saved.is_daily,
            sort_order=saved.sort_order,
            completed_today=False,
            completed_on=None,
            growth_delta=STORY_ISLAND_TASK_GROWTH_DELTA,
            created_at=saved.created_at,
            updated_at=saved.updated_at,
        )

    async def complete_story_island_task(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        task_id: uuid.UUID,
    ) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        task = await self.story_island_repo.get_task_by_id_and_user(task_id, user_id)
        if not island or island.is_archived or not task or task.island_id != island.id or task.is_archived:
            raise BusinessException("任务不存在或不可用", 404)
        completed_on = date.today()
        is_main = self._is_growth_main_island(island)
        if is_main:
            if not self.xp_grant_repo:
                raise BusinessException("成长服务未就绪", 503)
            earned_today = await self.xp_grant_repo.sum_for_user_on_date(
                user_id,
                completed_on,
                source=XP_SOURCE_MAIN_TASK,
            )
            remaining_daily = max(0, USER_DAILY_MAIN_TASK_XP_CAP - earned_today)
            xp_delta = min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining_daily)
            completion = await self.story_island_repo.save_task_and_add_growth(
                task,
                island,
                completed_on=completed_on,
                growth_delta=xp_delta,
                apply_to_island=False,
            )
            if completion is not None and xp_delta > 0:
                await self.xp_grant_repo.create_grant(
                    user_id=user_id,
                    grant_date=completed_on,
                    source=XP_SOURCE_MAIN_TASK,
                    amount=xp_delta,
                    task_completion_id=completion.id,
                )
            await self.refresh_growth_state(user_id)
        else:
            earned_today = await self.story_island_repo.sum_task_growth_for_island_on_date(
                user_id,
                island.id,
                completed_on,
            )
            remaining_daily = max(0, STORY_ISLAND_DAILY_TASK_GROWTH_CAP - earned_today)
            growth_delta = min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining_daily)
            growth_delta = self._clamp_story_island_total_growth(island, growth_delta)
            previous_growth = int(island.growth_value or 0)
            await self.story_island_repo.save_task_and_add_growth(
                task,
                island,
                completed_on=completed_on,
                growth_delta=growth_delta,
            )
            await self._sync_story_polaroids(
                user_id,
                island,
                previous_growth,
                int(island.growth_value or 0),
            )
        updated = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        if not updated:
            raise BusinessException("岛屿不存在或不可用", 404)
        return await self._story_island_read(user_id, updated)

    async def uncomplete_story_island_task(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        task_id: uuid.UUID,
    ) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        task = await self.story_island_repo.get_task_by_id_and_user(task_id, user_id)
        if not island or island.is_archived or not task or task.island_id != island.id or task.is_archived:
            raise BusinessException("任务不存在或不可用", 404)
        is_main = self._is_growth_main_island(island)
        previous_growth = int(island.growth_value or 0)
        completion = await self.story_island_repo.uncomplete_task_today_and_subtract_growth(
            task,
            island,
            completed_on=date.today(),
            apply_to_island=not is_main,
        )
        if completion is None:
            raise BusinessException("今日尚未完成该任务", 400)
        if is_main and self.xp_grant_repo:
            await self.xp_grant_repo.delete_by_task_completion(completion.id)
            await self.refresh_growth_state(user_id)
        elif not is_main:
            await self._sync_story_polaroids(
                user_id,
                island,
                previous_growth,
                int(island.growth_value or 0),
            )
        updated = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        if not updated:
            raise BusinessException("岛屿不存在或不可用", 404)
        return await self._story_island_read(user_id, updated)

    async def _sync_story_polaroids(
        self,
        user_id: uuid.UUID,
        island: StoryIsland,
        previous_growth: int,
        current_growth: int,
    ) -> None:
        if previous_growth == current_growth:
            return
        db = getattr(self.moment_repo, "db", None)
        if db is None:
            return
        try:
            from app.services.polaroid_service import PolaroidService

            await PolaroidService(db).on_story_growth(
                user_id,
                island,
                previous_growth,
                current_growth,
            )
        except Exception:
            logger.exception("story polaroid sync failed user_id={}", user_id)

    async def _sync_main_polaroids(
        self,
        user_id: uuid.UUID,
        previous_level: int,
        current_level: int,
    ) -> None:
        db = getattr(self.moment_repo, "db", None)
        if db is None:
            return
        try:
            from app.services.polaroid_service import PolaroidService

            await PolaroidService(db).on_main_level(user_id, previous_level, current_level)
        except Exception:
            logger.exception("main polaroid sync failed user_id={}", user_id)

    async def list_island_polaroids(self, user_id: uuid.UUID, island_id: uuid.UUID):
        from app.services.polaroid_service import PolaroidService

        db = getattr(self.moment_repo, "db", None)
        if db is None:
            raise BusinessException("拍立得服务未就绪", 503)
        return await PolaroidService(db).list_for_island(user_id, island_id)

    async def get_island_polaroid(self, user_id: uuid.UUID, polaroid_id: uuid.UUID):
        from app.services.polaroid_service import PolaroidService

        db = getattr(self.moment_repo, "db", None)
        if db is None:
            raise BusinessException("拍立得服务未就绪", 503)
        return await PolaroidService(db).get_one(user_id, polaroid_id)

    async def _release_side_island_daily_grant(
        self,
        user_id: uuid.UUID,
        moment: DailyMoment,
        island_id: uuid.UUID,
        delta: int,
    ) -> None:
        """这条日常离开辅岛时，扣回它自己加上的成长值。

        别的日常各自带着自己的 10 点，不把这一份转给它们。
        等级掉下去时，拍立得会一起退回。
        """
        del moment
        await self._subtract_moment_growth_from_island(user_id, island_id, delta)

    async def _subtract_moment_growth_from_island(
        self,
        user_id: uuid.UUID,
        island_id: uuid.UUID,
        delta: int,
    ) -> None:
        if delta <= 0 or not self.story_island_repo:
            return
        island = await self.story_island_repo.get_by_id_and_user(island_id, user_id)
        if not island or island.is_archived or self._is_growth_main_island(island):
            return
        previous_growth = int(island.growth_value or 0)
        island.growth_value = max(0, previous_growth - delta)
        await self.story_island_repo.save(island)
        await self._sync_story_polaroids(
            user_id,
            island,
            previous_growth,
            int(island.growth_value or 0),
        )

    async def _apply_moment_user_xp_grant(
        self,
        user_id: uuid.UUID,
        *,
        moment: DailyMoment,
        previous_island_id: uuid.UUID | None,
        new_island_id: uuid.UUID | None,
    ) -> None:
        if moment.moment_date != date.today():
            return
        if not self.xp_grant_repo:
            return

        visual = dict(moment.visual_payload or {})
        previous_growth_delta = int(visual.get("story_island_growth_delta") or 0)
        leaving = previous_island_id is not None and previous_island_id != new_island_id
        if leaving and previous_growth_delta > 0:
            await self._release_side_island_daily_grant(
                user_id,
                moment,
                previous_island_id,
                previous_growth_delta,
            )

        if new_island_id is None:
            await self.xp_grant_repo.delete_by_moment(moment.id)
            visual.pop("story_island_growth_delta", None)
            visual["user_xp_grant_delta"] = 0
            moment.visual_payload = visual
            await self.moment_repo.save(moment)
            await self.refresh_growth_state(user_id)
            return

        # 同岛重复确认：已发过辅岛成长则幂等跳过；首次确认则补发。
        if not leaving and previous_growth_delta > 0:
            return

        earned_today = await self.xp_grant_repo.sum_for_user_on_date(
            user_id,
            moment.moment_date,
            source=XP_SOURCE_MOMENT,
            exclude_moment_id=moment.id,
        )
        remaining_daily = max(0, USER_DAILY_MOMENT_XP_CAP - earned_today)
        xp_delta = min(STORY_ISLAND_MOMENT_GROWTH_DELTA, remaining_daily)

        await self.xp_grant_repo.delete_by_moment(moment.id)
        if xp_delta > 0:
            await self.xp_grant_repo.create_grant(
                user_id=user_id,
                grant_date=moment.moment_date,
                source=XP_SOURCE_MOMENT,
                amount=xp_delta,
                moment_id=moment.id,
            )

        island_growth_delta = 0
        growth_capped = False
        if self.story_island_repo:
            island = await self.story_island_repo.get_by_id_and_user(new_island_id, user_id)
            if island and not island.is_archived and not self._is_growth_main_island(island):
                earned_island_today = await self.story_island_repo.sum_moment_growth_for_island_on_date(
                    user_id,
                    new_island_id,
                    moment.moment_date,
                    exclude_moment_id=moment.id,
                )
                from app.services.polaroid_rules import story_island_moment_growth_grant

                previous_growth = int(island.growth_value or 0)
                island_growth_delta = story_island_moment_growth_grant(
                    previous_growth,
                    earned_today=earned_island_today,
                )
                growth_capped = (
                    island_growth_delta <= 0
                    and earned_island_today >= STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP
                )
                island_growth_delta = self._clamp_story_island_total_growth(
                    island,
                    island_growth_delta,
                )
                if island_growth_delta > 0:
                    island.growth_value = previous_growth + island_growth_delta
                    await self.story_island_repo.save(island)
                    await self._sync_story_polaroids(
                        user_id,
                        island,
                        previous_growth,
                        int(island.growth_value or 0),
                    )

        if island_growth_delta > 0:
            visual["story_island_growth_delta"] = island_growth_delta
            visual.pop("story_island_growth_capped", None)
        else:
            visual.pop("story_island_growth_delta", None)
            if growth_capped:
                visual["story_island_growth_capped"] = True
            else:
                visual.pop("story_island_growth_capped", None)
        visual["user_xp_grant_delta"] = xp_delta
        moment.visual_payload = visual
        await self.moment_repo.save(moment)
        await self.refresh_growth_state(user_id)

    async def _revert_moment_user_xp_grant(
        self,
        user_id: uuid.UUID,
        moment: DailyMoment,
    ) -> None:
        if not self.xp_grant_repo:
            return
        visual = dict(moment.visual_payload or {})
        previous_growth_delta = int(visual.get("story_island_growth_delta") or 0)
        if moment.story_island_id is not None and previous_growth_delta > 0:
            if moment.moment_date == date.today():
                await self._release_side_island_daily_grant(
                    user_id,
                    moment,
                    moment.story_island_id,
                    previous_growth_delta,
                )
            else:
                await self._subtract_moment_growth_from_island(
                    user_id,
                    moment.story_island_id,
                    previous_growth_delta,
                )
        await self.xp_grant_repo.delete_by_moment(moment.id)
        visual.pop("story_island_growth_delta", None)
        visual["user_xp_grant_delta"] = 0
        moment.visual_payload = visual
        await self.moment_repo.save(moment)
        await self.refresh_growth_state(user_id)

    @staticmethod
    def _clamp_story_island_total_growth(island: StoryIsland, delta: int) -> int:
        """满级后仍累加成长值，不再按 size 上限截断。"""
        if delta <= 0:
            return 0
        return delta

    async def _resolve_story_island_for_tag(
        self,
        user_id: uuid.UUID,
        primary_tag: str | None,
    ) -> StoryIsland | None:
        if not self.story_island_repo:
            return None
        await self.ensure_default_story_islands(user_id)
        categories = await self.story_island_repo.list_categories()
        normalized = (primary_tag or "").strip()
        category_id = "life"
        for category in categories:
            if normalized in {category.label, CATEGORY_DISPLAY_LABELS.get(category.id, "")}:
                category_id = category.id
                break
        islands = await self.story_island_repo.list_by_user_and_category(user_id, category_id)
        picked = self._prefer_story_island(islands)
        if picked is not None:
            return picked
        fallback = await self.story_island_repo.list_by_user_and_category(user_id, "life")
        return self._prefer_story_island(fallback)

    @staticmethod
    def _prefer_story_island(islands: list[StoryIsland]) -> StoryIsland | None:
        """自动归岛跳过成长主岛。主岛只在用户手动选择时接收日常。"""
        for island in islands:
            if not StoryIslandRepository.is_growth_main_island(island):
                return island
        return None

    @staticmethod
    def _sort_story_island_categories(categories: list, order: list[str]) -> list:
        if not order:
            return categories
        by_id = {category.id: category for category in categories}
        sorted_categories = []
        for category_id in order:
            category = by_id.pop(category_id, None)
            if category is not None:
                sorted_categories.append(category)
        remaining = sorted(
            by_id.values(),
            key=lambda item: (item.sort_order, item.id),
        )
        sorted_categories.extend(remaining)
        return sorted_categories

    @staticmethod
    def _story_island_size_kind(size_kind: str | None) -> str:
        if size_kind in STORY_ISLAND_SIZE_MAX_LEVELS:
            return size_kind
        return "large"

    @classmethod
    def _story_island_max_level(cls, size_kind: str | None) -> int:
        return STORY_ISLAND_SIZE_MAX_LEVELS[cls._story_island_size_kind(size_kind)]

    @classmethod
    def _story_island_growth_target(cls, size_kind: str | None) -> int:
        return STORY_ISLAND_SIZE_TARGETS[cls._story_island_size_kind(size_kind)]

    @classmethod
    def _story_island_thresholds(
        cls,
        size_kind: str | None = None,
        building_count: int | None = None,
    ) -> list[int]:
        """按尺寸截断满级：小岛 4 / 中岛 7 / 大岛 10。

        Lv1 固定 30（首条日常即可开启），其余级距把剩余成长值均分到该尺寸
        growth_target。
        """
        kind = cls._story_island_size_kind(size_kind)
        max_level = building_count or cls._story_island_max_level(kind)
        max_level = max(1, min(int(max_level), cls._story_island_max_level(kind)))
        target = cls._story_island_growth_target(kind)
        if max_level <= 1:
            return [target]

        first = min(STORY_ISLAND_GROWTH_PER_LEVEL, max(STORY_ISLAND_TASK_GROWTH_DELTA, target // max_level))
        thresholds = [first]
        remaining = max(0, target - first)
        for level in range(2, max_level + 1):
            desired = first + round(remaining * (level - 1) / (max_level - 1))
            thresholds.append(desired)
        thresholds[-1] = target
        for index in range(1, len(thresholds)):
            thresholds[index] = max(
                thresholds[index],
                thresholds[index - 1] + STORY_ISLAND_TASK_GROWTH_DELTA,
            )
        thresholds[-1] = target
        return thresholds

    @classmethod
    def _story_island_current_level(cls, size_kind: str | None, growth_value: int) -> int:
        level = 0
        for index, threshold in enumerate(cls._story_island_thresholds(size_kind), start=1):
            if growth_value >= threshold:
                level = index
        return min(level, cls._story_island_max_level(size_kind))

    @classmethod
    def _side_island_level(cls, size_kind: str | None, growth_value: int) -> int:
        """辅岛创建即是 Lv1。未跨过首级门槛时也显示 1，主岛不走这里。"""
        level = cls._story_island_current_level(size_kind, growth_value)
        return max(1, level)

    @classmethod
    def _story_island_progression_plan(
        cls,
        category_id: str,
        size_kind: str | None,
        growth_value: int,
        active_dates: list[date],
    ) -> list[dict]:
        ordered_dates = sorted(set(active_dates))
        thresholds = cls._story_island_thresholds(size_kind)
        plan: list[dict] = []
        for level, threshold in enumerate(thresholds, start=1):
            # 写日常只增加成长值，不一定有任务完成日。等级够了就要解锁，
            # 否则客户端会一直停在「还需 0」并且不换建筑。
            if growth_value >= threshold:
                if ordered_dates:
                    unlocked_at = ordered_dates[
                        min(level - 1, len(ordered_dates) - 1)
                    ].isoformat()
                else:
                    unlocked_at = "2000-01-01"
            else:
                unlocked_at = None
            ring = STORY_ISLAND_RING_BY_LEVEL[level]
            plan.append(
                {
                    "level": level,
                    "threshold_day": threshold,
                    "threshold_growth": threshold,
                    "building_type": story_island_building_type(category_id, level),
                    "ring": ring,
                    "placement": "center" if ring == "center" else f"{ring}_ring",
                    "unlocked_at": unlocked_at,
                    "visual_description": cls._story_island_stage_description(level),
                }
            )
        return plan

    @staticmethod
    def _story_island_task_reads(
        rows: list[tuple[StoryIslandTask, object | None]],
    ) -> list[StoryIslandTaskRead]:
        out: list[StoryIslandTaskRead] = []
        for task, completion in rows:
            out.append(
                StoryIslandTaskRead(
                    id=task.id,
                    island_id=task.island_id,
                    title=task.title,
                    is_daily=task.is_daily,
                    sort_order=task.sort_order,
                    completed_today=completion is not None,
                    completed_on=getattr(completion, "completed_on", None),
                    growth_delta=getattr(completion, "growth_delta", STORY_ISLAND_TASK_GROWTH_DELTA),
                    created_at=task.created_at,
                    updated_at=task.updated_at,
                )
            )
        return out

    async def _story_island_read(
        self,
        user_id: uuid.UUID,
        island: StoryIsland,
        *,
        rewards_user_growth: bool | None = None,
    ) -> StoryIslandRead:
        if not self.story_island_repo:
            raise BusinessException("岛屿服务未就绪", 503)
        counts = await self.story_island_repo.count_moments_by_island(user_id)
        dominant_moods = await self.story_island_repo.dominant_mood_by_island(user_id)
        active_dates = await self.story_island_repo.task_completion_dates_by_island(user_id)
        today_tasks = await self.story_island_repo.list_today_tasks_by_island(user_id, date.today())
        dates = active_dates.get(island.id, [])
        unlocked = [
            unlock.decor_id
            for unlock in sorted(island.decor_unlocks, key=lambda item: item.unlock_order)
        ]
        growth_target = self._story_island_growth_target(island.size_kind)
        is_main = (
            rewards_user_growth
            if rewards_user_growth is not None
            else self._is_growth_main_island(island)
        )
        return StoryIslandRead(
            id=island.id,
            category_id=island.category_id,
            name=island.name,
            sort_order=island.sort_order,
            size_kind=island.size_kind,
            growth_value=island.growth_value,
            growth_target=growth_target,
            cover_image_key=island.cover_image_key,
            background_config=dict(island.background_config or {}),
            story_count=counts.get(island.id, 0),
            dominant_mood=dominant_moods.get(island.id),
            active_days=len(dates),
            current_level=self._side_island_level(
                island.size_kind,
                island.growth_value,
            )
            if not is_main
            else self._story_island_current_level(
                island.size_kind,
                island.growth_value,
            ),
            progression_plan=self._story_island_progression_plan(
                island.category_id,
                island.size_kind,
                island.growth_value,
                dates,
            ),
            unlocked_decor_ids=unlocked,
            today_tasks=self._story_island_task_reads(today_tasks.get(island.id, [])),
            is_archived=island.is_archived,
            rewards_user_growth=is_main,
            created_at=island.created_at,
            updated_at=island.updated_at,
        )

    @staticmethod
    def _story_island_stage_description(level: int) -> str:
        if level <= 3:
            return "外圈轻量建筑，分散出现，表达刚开始投入时间。"
        if level <= 6:
            return "中圈建筑形成路径和结构，岛屿逐渐有秩序。"
        if level <= 9:
            return "内圈建筑向中心聚合，呈现长期坚持后的稳定生态。"
        return "中心地标完成，代表该岛目标阶段性达成。"

    async def _resolve_moment_tags(
        self, payload: DailyMomentCreate | DailyMomentUpdate
    ) -> tuple[list[str], str, str | None, list[str], list[str], str | None]:
        if payload.primary_tag:
            return await self._resolve_manual_moment_tags(payload)

        if not self.growth_tag_repo:
            raise BusinessException("标签服务未就绪", 503)
        categories = await self.growth_tag_repo.list_categories(active_only=True)
        analysis = await self.moment_analysis.analyze(payload.note, categories)
        event_tags = self.moment_analysis.build_event_tags(analysis)
        return (
            event_tags,
            analysis.legacy_emotion_tag,
            analysis.primary_tag,
            analysis.secondary_tags,
            analysis.growth_points,
            analysis.emotion,
        )

    async def _resolve_manual_moment_tags(
        self, payload: DailyMomentCreate | DailyMomentUpdate
    ) -> tuple[list[str], str, str | None, list[str], list[str], str | None]:
        if not self.growth_tag_repo:
            raise BusinessException("标签服务未就绪", 503)
        from app.services.moment_analysis_service import AI_EMOTION_TO_LEGACY

        primary = (payload.primary_tag or "").strip()
        if not primary:
            raise BusinessException("请选择一级标签", 400)
        categories = await self.growth_tag_repo.list_categories(active_only=True)
        catalog = self.moment_analysis.build_catalog(categories)
        if primary not in catalog.primary_labels:
            raise BusinessException("无效的一级标签", 400)

        allowed = catalog.secondary_by_primary.get(primary, set())
        secondary: list[str] = []
        for item in payload.secondary_tags or []:
            label = str(item).strip()
            if label in allowed and label not in secondary:
                secondary.append(label)

        ai_emotion = (payload.ai_emotion or "").strip() or None
        if ai_emotion:
            from app.config.emotion_catalog import AI_LABEL_TO_EMOTION_ID, EMOTION_LEGACY_MOOD

            emotion_id = AI_LABEL_TO_EMOTION_ID.get(ai_emotion, "ping_jing")
            legacy = EMOTION_LEGACY_MOOD[emotion_id]
        elif payload.emotion_tag:
            from app.config.emotion_catalog import normalize_emotion_id, EMOTION_LABELS, EMOTION_LEGACY_MOOD

            emotion_id = normalize_emotion_id(payload.emotion_tag)
            legacy = EMOTION_LEGACY_MOOD[emotion_id]
            ai_emotion = EMOTION_LABELS[emotion_id]
        else:
            legacy = "calm"
            ai_emotion = "平静"

        event_tags = [primary, *secondary]
        return event_tags, legacy, primary, secondary, [], ai_emotion

    @staticmethod
    def _finalize_moment_scene(
        scene: dict,
        *,
        primary_tag: str | None,
        secondary_tags: list[str],
        growth_points: list[str],
        ai_emotion: str | None,
    ) -> dict:
        visual = dict(scene.get("visual_payload") or {})
        if primary_tag:
            visual["primary_tag"] = primary_tag
        if secondary_tags:
            visual["secondary_tags"] = secondary_tags
        if growth_points:
            visual["growth_points"] = growth_points
        if ai_emotion:
            visual["ai_emotion"] = ai_emotion
        else:
            visual.pop("ai_emotion", None)
        ensure_visual_prop_label(visual)
        return {**scene, "visual_payload": visual}

    @staticmethod
    def _sync_scene_expression_to_emotion(scene: dict, emotion_tag: str) -> dict:
        visual = dict(scene.get("visual_payload") or {})
        visual["expression"] = CompanionActionAIService.expression_for_emotion_tag(
            emotion_tag
        )
        visual["emotion_tag"] = emotion_tag
        visual["island_mood"] = emotion_tag
        return {**scene, "visual_payload": visual}

    async def create_moment(self, user_id: uuid.UUID, payload: DailyMomentCreate) -> DailyMoment:
        profile = await self.get_profile(user_id)
        if not profile.companion_style:
            raise BusinessException("请先选择成长伙伴形象", 400)

        target_date = payload.moment_date or date.today()
        if target_date > date.today():
            raise BusinessException("不能补录未来日期的日常", 400)

        if payload.client_event_id:
            existing = await self.moment_repo.get_by_client_event_id(
                user_id, payload.client_event_id
            )
            if existing:
                await self.refresh_growth_state(user_id)
                return existing

        (
            event_tags,
            emotion_tag,
            primary_tag,
            secondary_tags,
            growth_points,
            ai_emotion,
        ) = await self._resolve_moment_tags(payload)
        story_island = await self._resolve_story_island_for_tag(user_id, primary_tag)

        scene = await self._build_companion_scene(
            user_id,
            profile,
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=payload.note,
        )
        scene = self._finalize_moment_scene(
            scene,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
        )
        if story_island:
            visual = dict(scene.get("visual_payload") or {})
            visual["story_island_id"] = str(story_island.id)
            visual["story_island_name"] = story_island.name
            visual["story_island_category_id"] = story_island.category_id
            scene = {**scene, "visual_payload": visual}
        moment = DailyMoment(
            user_id=user_id,
            event_tags=event_tags,
            emotion_tag=emotion_tag,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
            story_island_id=story_island.id if story_island else None,
            note=payload.note,
            content_type=CONTENT_TYPE_TEXT,
            client_event_id=payload.client_event_id,
            companion_scene=scene["companion_scene"],
            companion_pose=scene["companion_pose"],
            visual_payload=scene["visual_payload"],
            photos=[],
            moment_date=target_date,
        )
        created = await self.moment_repo.create(moment)
        awards_growth = target_date == date.today()
        if story_island and awards_growth:
            await self._apply_moment_user_xp_grant(
                user_id,
                moment=created,
                previous_island_id=None,
                new_island_id=story_island.id,
            )
        if (
            ai_emotion
            and not profile.today_mood
            and created.moment_date == date.today()
        ):
            from app.config.emotion_catalog import AI_LABEL_TO_EMOTION_ID

            profile.today_mood = AI_LABEL_TO_EMOTION_ID.get(ai_emotion, "ping_jing")
            await self.profile_repo.save(profile)
        if awards_growth:
            await self.refresh_growth_state(user_id)
        logger.info(
            "moment created user_id={} moment_id={} date={} content_type={} primary_tag={} ai_emotion={} story_island_id={} awards_growth={}",
            user_id,
            created.id,
            created.moment_date,
            created.content_type,
            created.primary_tag,
            created.ai_emotion,
            created.story_island_id,
            awards_growth,
        )
        return created

    async def create_voice_moment(
        self,
        user_id: uuid.UUID,
        upload,
        *,
        voice_duration: int,
        client_event_id: str | None = None,
        moment_date: date | None = None,
    ) -> DailyMoment:
        profile = await self.get_profile(user_id)
        if not profile.companion_style:
            raise BusinessException("请先选择成长伙伴形象", 400)

        target_date = moment_date or date.today()
        if target_date > date.today():
            raise BusinessException("不能补录未来日期的日常", 400)

        if client_event_id:
            existing = await self.moment_repo.get_by_client_event_id(
                user_id, client_event_id
            )
            if existing:
                await self.refresh_growth_state(user_id)
                return existing

        meta = await self.moment_voice.save_upload(
            user_id=user_id,
            upload=upload,
            voice_duration=voice_duration,
        )

        event_tags = ["生活"]
        emotion_tag = "calm"
        primary_tag = "生活"
        secondary_tags: list[str] = []
        growth_points: list[str] = []
        ai_emotion = "平静"
        story_island = await self._resolve_story_island_for_tag(user_id, primary_tag)

        scene = self.scene_service.build(
            companion_style=profile.companion_style,
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=None,
        )
        scene = self._finalize_moment_scene(
            scene,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
        )
        visual = dict(scene.get("visual_payload") or {})
        visual["voice_analysis_pending"] = True
        if story_island:
            visual["story_island_id"] = str(story_island.id)
            visual["story_island_name"] = story_island.name
            visual["story_island_category_id"] = story_island.category_id
        scene = {**scene, "visual_payload": visual}

        moment = DailyMoment(
            user_id=user_id,
            event_tags=event_tags,
            emotion_tag=emotion_tag,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
            story_island_id=story_island.id if story_island else None,
            note=None,
            content_type=CONTENT_TYPE_VOICE,
            voice_url=meta["url_path"],
            voice_duration=meta["voice_duration"],
            voice_size=meta["size_bytes"],
            speech_text=None,
            speech_status="pending",
            client_event_id=client_event_id,
            companion_scene=scene["companion_scene"],
            companion_pose=scene["companion_pose"],
            visual_payload=scene["visual_payload"],
            photos=[],
            moment_date=target_date,
        )
        try:
            created = await self.moment_repo.create(moment)
        except IntegrityError:
            await self.moment_repo.db.rollback()
            if client_event_id:
                existing = await self.moment_repo.get_by_client_event_id(
                    user_id, client_event_id
                )
                if existing:
                    try:
                        await self.refresh_growth_state(user_id)
                    except Exception:
                        logger.exception(
                            "growth refresh after duplicate voice moment failed user_id={}",
                            user_id,
                        )
                        await self.moment_repo.db.rollback()
                    return existing
            raise
        awards_growth = target_date == date.today()
        if story_island and awards_growth:
            await self._apply_moment_user_xp_grant(
                user_id,
                moment=created,
                previous_island_id=None,
                new_island_id=story_island.id,
            )
        await schedule_voice_transcription(
            moment_id=created.id,
            user_id=user_id,
            audio_path=meta["file_path"],
            voice_url=meta["url_path"],
        )
        if awards_growth:
            await self.refresh_growth_state(user_id)
        logger.info(
            "voice moment created user_id={} moment_id={} date={} story_island_id={} voice_duration={} voice_size={} awards_growth={} pending_analysis={}",
            user_id,
            created.id,
            created.moment_date,
            created.story_island_id,
            meta["voice_duration"],
            meta["size_bytes"],
            awards_growth,
            True,
        )
        return created

    async def transcribe_speech_note(
        self,
        user_id: uuid.UUID,
        upload,
        *,
        voice_duration: int,
    ) -> str:
        """文字记录按住说话：仅转写，不创建日常。"""
        raw = await self.moment_voice.read_validated_voice(
            upload,
            voice_duration=voice_duration,
        )
        tmp_dir = self.moment_voice.root / "tmp" / str(user_id)
        tmp_dir.mkdir(parents=True, exist_ok=True)
        tmp_path = tmp_dir / f"{uuid.uuid4()}.m4a"
        try:
            tmp_path.write_bytes(raw)
            text = await MomentTranscriptionService().transcribe(tmp_path)
            return text.strip()
        except BusinessException:
            raise
        except RuntimeError as exc:
            message = str(exc).strip()
            if "识别结果为空" in message:
                raise BusinessException("未识别到语音，请重试", 400) from exc
            raise BusinessException("语音转文字失败，请稍后重试", 502) from exc
        except TimeoutError as exc:
            raise BusinessException("语音转文字超时，请稍后重试", 504) from exc
        except Exception as exc:
            logger.exception(
                "speech transcription failed user_id={} err={}",
                user_id,
                exc,
            )
            raise BusinessException("语音转文字失败，请稍后重试", 502) from exc
        finally:
            tmp_path.unlink(missing_ok=True)

    async def replace_voice_moment(
        self,
        user_id: uuid.UUID,
        moment_id: uuid.UUID,
        upload,
        *,
        voice_duration: int,
    ) -> DailyMoment:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        if moment.content_type != CONTENT_TYPE_VOICE:
            raise BusinessException("仅语音日常支持重新录制", 400)
        self._ensure_moment_editable(moment)
        profile = await self.get_profile(user_id)
        if not profile.companion_style:
            raise BusinessException("请先选择成长伙伴形象", 400)

        self.moment_voice.delete_voice_file(moment.voice_url)
        meta = await self.moment_voice.save_upload(
            user_id=user_id,
            upload=upload,
            voice_duration=voice_duration,
            on_date=moment.moment_date,
        )

        event_tags = ["生活"]
        emotion_tag = "calm"
        primary_tag = "生活"
        secondary_tags: list[str] = []
        growth_points: list[str] = []
        ai_emotion = "平静"

        scene = self.scene_service.build(
            companion_style=profile.companion_style,
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=None,
        )
        scene = self._finalize_moment_scene(
            scene,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
        )
        visual = dict(scene.get("visual_payload") or {})
        visual["voice_analysis_pending"] = True
        scene = {**scene, "visual_payload": visual}

        moment.voice_url = meta["url_path"]
        moment.voice_duration = meta["voice_duration"]
        moment.voice_size = meta["size_bytes"]
        moment.speech_text = None
        moment.speech_status = "pending"
        moment.event_tags = event_tags
        moment.emotion_tag = emotion_tag
        moment.primary_tag = primary_tag
        moment.secondary_tags = secondary_tags
        moment.growth_points = growth_points
        moment.ai_emotion = ai_emotion
        moment.companion_scene = scene["companion_scene"]
        moment.companion_pose = scene["companion_pose"]
        moment.visual_payload = scene["visual_payload"]

        saved = await self.moment_repo.save(moment)
        await schedule_voice_transcription(
            moment_id=saved.id,
            user_id=user_id,
            audio_path=meta["file_path"],
            voice_url=meta["url_path"],
        )
        await self.refresh_growth_state(user_id)
        return saved

    def _ensure_moment_editable(self, moment: DailyMoment) -> None:
        if moment.moment_date > date.today():
            raise BusinessException("不能修改未来日期的日常", 403)

    async def update_moment(
        self, user_id: uuid.UUID, moment_id: uuid.UUID, payload: DailyMomentUpdate
    ) -> DailyMoment:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        self._ensure_moment_editable(moment)
        profile = await self.get_profile(user_id)
        if not profile.companion_style:
            raise BusinessException("请先选择成长伙伴形象", 400)

        (
            event_tags,
            emotion_tag,
            primary_tag,
            secondary_tags,
            growth_points,
            ai_emotion,
        ) = await self._resolve_moment_tags(payload)

        scene_note = get_story_content(moment) if is_voice_moment(moment) else payload.note
        scene = await self._build_companion_scene(
            user_id,
            profile,
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=scene_note or None,
        )
        scene = self._finalize_moment_scene(
            scene,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
        )
        if ai_emotion or payload.emotion_tag:
            scene = self._sync_scene_expression_to_emotion(scene, emotion_tag)

        moment.event_tags = event_tags
        moment.emotion_tag = emotion_tag
        moment.primary_tag = primary_tag
        moment.secondary_tags = secondary_tags
        moment.growth_points = growth_points
        moment.ai_emotion = ai_emotion
        if not is_voice_moment(moment):
            moment.note = payload.note
        moment.companion_scene = scene["companion_scene"]
        moment.companion_pose = scene["companion_pose"]
        moment.visual_payload = scene["visual_payload"]
        saved = await self.moment_repo.save(moment)
        await self.refresh_growth_state(user_id)
        return saved

    async def update_moment_tags(
        self,
        user_id: uuid.UUID,
        moment_id: uuid.UUID,
        payload: DailyMomentTagsUpdate,
    ) -> DailyMoment:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        self._ensure_moment_editable(moment)
        profile = await self.get_profile(user_id)
        if not profile.companion_style:
            raise BusinessException("请先选择成长伙伴形象", 400)

        manual = DailyMomentCreate(
            note=get_story_content(moment) or "（语音记录）",
            primary_tag=payload.primary_tag,
            secondary_tags=payload.secondary_tags,
            ai_emotion=payload.ai_emotion,
            emotion_tag=payload.emotion_tag,
        )
        (
            event_tags,
            emotion_tag,
            primary_tag,
            secondary_tags,
            growth_points,
            ai_emotion,
        ) = await self._resolve_manual_moment_tags(manual)

        scene_note = get_story_content(moment) or None
        scene = await self._build_companion_scene(
            user_id,
            profile,
            emotion_tag=emotion_tag,
            event_tags=event_tags,
            note=scene_note,
        )
        scene = self._finalize_moment_scene(
            scene,
            primary_tag=primary_tag,
            secondary_tags=secondary_tags,
            growth_points=growth_points,
            ai_emotion=ai_emotion,
        )

        moment.event_tags = event_tags
        moment.emotion_tag = emotion_tag
        moment.primary_tag = primary_tag
        moment.secondary_tags = secondary_tags
        moment.growth_points = growth_points
        moment.ai_emotion = ai_emotion
        moment.companion_scene = scene["companion_scene"]
        moment.companion_pose = scene["companion_pose"]
        moment.visual_payload = scene["visual_payload"]
        saved = await self.moment_repo.save(moment)
        await self.refresh_growth_state(user_id)
        return saved

    async def list_today_moments(self, user_id: uuid.UUID) -> list[DailyMoment]:
        return await self.moment_repo.list_by_user_and_date(user_id, date.today())

    async def list_moments(self, user_id: uuid.UUID, *, days: int = 90) -> list[DailyMoment]:
        since = date.today() - timedelta(days=max(1, min(days, 365)))
        return await self.moment_repo.list_by_user_since(user_id, since)

    async def list_moments_for_date(self, user_id: uuid.UUID, moment_date: date) -> list[DailyMoment]:
        return await self.moment_repo.list_by_user_and_date(user_id, moment_date)

    async def list_moments_in_range(
        self,
        user_id: uuid.UUID,
        start: date,
        end: date,
    ) -> list[DailyMoment]:
        if end < start:
            raise BusinessException("结束日期不能早于开始日期", 400)
        if (end - start).days > 30:
            raise BusinessException("日期范围不能超过一个月", 400)
        return await self.moment_repo.list_by_user_between(user_id, start, end)

    async def list_moment_dates(self, user_id: uuid.UUID, *, days: int = 90) -> list[date]:
        since = date.today() - timedelta(days=max(1, min(days, 365)))
        return await self.moment_repo.list_distinct_dates_since(user_id, since)

    async def get_growth_summary(self, user_id: uuid.UUID, *, days: int = 365) -> GrowthSummaryRead:
        state = await self.refresh_growth_state(user_id, days=days)
        if state:
            return self._growth_state_to_read(state)
        profile = await self.get_profile(user_id)
        since = date.today() - timedelta(days=max(30, min(days, 730)))
        moments = await self.moment_repo.list_by_user_since(user_id, since)
        reports: list = []
        if self.mood_report_repo:
            reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        summary = self.growth_points.compute(
            moments=moments,
            reports=reports,
            today=date.today(),
            profile_today_mood=profile.today_mood,
        )
        return GrowthSummaryRead(
            growth_value=summary.growth_value,
            level=summary.level,
            level_title=summary.level_title,
            streak_days=summary.streak_days,
            max_streak_days=summary.max_streak_days,
            next_level=summary.next_level,
            next_level_title=summary.next_level_title,
            xp_into_level=summary.xp_into_level,
            xp_for_next_level=summary.xp_for_next_level,
            island_stage=summary.island_stage,
            unlock_label=summary.unlock_label,
            today_mood=summary.today_mood,
            today_weather_label=summary.today_weather_label,
        )

    async def get_building_unlocks(self, user_id: uuid.UUID) -> list[BuildingUnlockRead]:
        if not self.building_unlock_service:
            return []
        await self.refresh_growth_state(user_id)
        rows = await self.building_unlock_service.list_for_user(user_id)
        return [
            BuildingUnlockRead(
                building_id=row.building_id,
                unlock_level=row.unlock_level,
                unlocked_at=row.unlocked_at,
            )
            for row in rows
        ]

    @staticmethod
    def _growth_state_to_read(state: UserGrowthState) -> GrowthSummaryRead:
        return GrowthSummaryRead(
            growth_value=state.growth_value,
            level=state.level,
            level_title=state.level_title,
            streak_days=state.streak_days,
            max_streak_days=state.max_streak_days,
            next_level=state.next_level,
            next_level_title=state.next_level_title,
            xp_into_level=state.xp_into_level,
            xp_for_next_level=state.xp_for_next_level,
            island_stage=state.island_stage,
            unlock_label=state.unlock_label,
            today_mood=state.today_mood,
            today_weather_label=state.today_weather_label,
        )

    @staticmethod
    def _island_seed_for_user(user_id: uuid.UUID) -> int:
        return int(user_id.int % 1_000_000_000)

    async def refresh_growth_state(
        self, user_id: uuid.UUID, *, days: int = 365
    ) -> UserGrowthState | None:
        if not self.growth_state_repo:
            return None
        profile = await self.get_profile(user_id)
        since = date.today() - timedelta(days=max(30, min(days, 730)))
        moments = await self.moment_repo.list_by_user_since(user_id, since)
        all_moments = await self.moment_repo.list_by_user(user_id)
        reports: list = []
        if self.mood_report_repo:
            reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        summary = self.growth_points.compute(
            moments=moments,
            reports=reports,
            today=date.today(),
            profile_today_mood=profile.today_mood,
        )
        bonus_xp = 0
        if self.xp_grant_repo:
            bonus_xp = await self.xp_grant_repo.sum_all_for_user(user_id)
        total_growth = summary.growth_value + bonus_xp
        level, title = self.growth_points._resolve_level(total_growth)
        next_lv, next_title, xp_into, xp_need = self.growth_points._next_level_progress(
            total_growth,
            level,
        )
        fragment_count, emotion_totals = aggregate_emotion_fragments(all_moments)
        existing = await self.growth_state_repo.get_by_user_id(user_id)
        previous_level = existing.level if existing is not None else None
        previous_growth = existing.growth_value if existing is not None else None
        island_seed = (
            existing.island_seed
            if existing and existing.island_seed
            else self._island_seed_for_user(user_id)
        )
        state = UserGrowthState(
            user_id=user_id,
            growth_value=total_growth,
            level=level,
            level_title=title,
            streak_days=summary.streak_days,
            max_streak_days=summary.max_streak_days,
            next_level=next_lv,
            next_level_title=next_title,
            xp_into_level=xp_into,
            xp_for_next_level=xp_need,
            island_stage=level,
            unlock_label=LEVEL_UNLOCKS.get(level, ""),
            today_mood=summary.today_mood,
            today_weather_label=summary.today_weather_label,
            emotion_fragment_count=fragment_count,
            emotion_totals=emotion_totals,
            island_seed=island_seed,
        )
        saved = await self.growth_state_repo.upsert(state)
        logger.info(
            "growth refreshed user_id={} growth_value={} previous_growth={} level={} previous_level={} upgraded={} streak_days={} bonus_xp={}",
            user_id,
            total_growth,
            previous_growth,
            level,
            previous_level,
            previous_level is not None and level > previous_level,
            summary.streak_days,
            bonus_xp,
        )
        if self.building_unlock_service:
            await self.building_unlock_service.sync_for_user(
                user_id=user_id,
                growth_value=total_growth,
                moments=all_moments,
                reports=reports,
                profile_today_mood=profile.today_mood,
            )
        if previous_level is not None and previous_level != level:
            await self._sync_main_polaroids(user_id, previous_level, level)
        return saved

    @staticmethod
    def _mood_period_start(period: str, today: date) -> date:
        if period == "week":
            return today - timedelta(days=today.weekday())
        if period == "month":
            return today.replace(day=1)
        if period == "year":
            return today.replace(month=1, day=1)
        return today

    @staticmethod
    def _mood_report_to_read(report: DailyMoodReport) -> dict:
        return {
            "report_date": report.report_date.isoformat(),
            "category_filter": report.category_filter,
            "mood_counts": report.mood_counts or {},
            "radar_scores": report.radar_scores or {},
            "moment_count": report.moment_count,
            "insight_summary": report.insight_summary,
            "warm_suggestion": report.warm_suggestion,
            "concern_label": USER_CONCERN_LABEL.get(
                report.concern_level, "状态平稳"
            ),
            "ai_generated": report.ai_generated,
            "analysis_source": "stored",
            "uploaded_at": report.updated_at.isoformat(),
            "weekly_hint": "",
            "weekly_trend_label": "",
        }

    async def get_mood_period_summary(
        self,
        user_id: uuid.UUID,
        *,
        period: str = "today",
        category_filter: str | None = None,
        attempt: int = 1,
    ) -> dict:
        profile = await self.get_profile(user_id)
        companion_name = display_name_for_role(
            profile.companion_role_id,
            legacy_gender=profile.gender,
        )
        today = date.today()
        fetch_days = {
            "today": 1,
            "week": 7,
            "month": 31,
            "year": 365,
        }.get(period, 1)
        since = today - timedelta(days=max(1, fetch_days))
        moments = await self.moment_repo.list_by_user_since(user_id, since)
        return await self.mood_period_summary_service.build_summary(
            moments,
            period=period,
            category_filter=category_filter,
            today=today,
            companion_name=companion_name,
            attempt=attempt,
        )

    async def list_mood_period_moments(
        self,
        user_id: uuid.UUID,
        *,
        period: str,
        category_filter: str | None = None,
        page: int = 1,
        page_size: int = 10,
    ) -> dict:
        today = date.today()
        since = self._mood_period_start(period, today)
        safe_page = max(1, page)
        safe_size = max(1, min(page_size, 50))
        total, items = await self.moment_repo.list_by_user_period_paginated(
            user_id,
            since=since,
            until=today,
            category_filter=category_filter,
            page=safe_page,
            page_size=safe_size,
        )
        return {
            "total": total,
            "page": safe_page,
            "page_size": safe_size,
            "items": items,
        }

    async def list_mood_reports_for_period(
        self, user_id: uuid.UUID, *, period: str = "today"
    ) -> list[dict]:
        if not self.mood_report_repo:
            return []
        today = date.today()
        since = self._mood_period_start(period, today)
        reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        visible = [r for r in reports if r.report_date <= today]
        visible.sort(key=lambda r: r.report_date, reverse=True)
        return [self._mood_report_to_read(r) for r in visible]

    async def get_mood_report_check_in(
        self, user_id: uuid.UUID, *, days: int = 365
    ) -> dict:
        today = date.today()
        if not self.mood_report_repo:
            return self._empty_mood_check_in(today)
        since = date.today() - timedelta(days=max(30, min(days, 730)))
        reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        report_dates = sorted({r.report_date for r in reports})
        today_report = await self.mood_report_repo.get_by_user_and_date(user_id, today)
        today_moments = await self.moment_repo.list_by_user_and_date(user_id, today)
        current_count = len(today_moments)
        reported_count = today_report.moment_count if today_report else 0
        has_pending = current_count > reported_count
        all_synced = (
            today_report is not None and current_count > 0 and not has_pending
        )
        report_set = set(report_dates)
        return {
            "current_streak": self._mood_report_current_streak(report_dates, today),
            "max_streak": self._mood_report_max_streak(report_dates),
            "total_check_in_days": len(report_dates),
            "checked_in_today": today_report is not None,
            "today_moment_count": current_count,
            "reported_moment_count": reported_count,
            "has_pending_stories": has_pending,
            "all_synced_today": all_synced,
            "week_days": self._build_check_in_week_days(report_set, today),
        }

    @staticmethod
    def _build_check_in_week_days(report_dates: set[date], today: date) -> list[dict]:
        weekday_zh = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        days_since_sunday = (today.weekday() + 1) % 7
        week_start = today - timedelta(days=days_since_sunday)
        week: list[dict] = []
        for i in range(7):
            d = week_start + timedelta(days=i)
            week.append(
                {
                    "date": d.isoformat(),
                    "weekday_label": weekday_zh[d.weekday()],
                    "checked_in": d in report_dates,
                    "is_today": d == today,
                    "is_future": d > today,
                }
            )
        return week

    @staticmethod
    def _empty_mood_check_in(today: date) -> dict:
        return {
            "current_streak": 0,
            "max_streak": 0,
            "total_check_in_days": 0,
            "checked_in_today": False,
            "today_moment_count": 0,
            "reported_moment_count": 0,
            "has_pending_stories": False,
            "all_synced_today": False,
            "week_days": ProfileService._build_check_in_week_days(set(), today),
        }

    @staticmethod
    def _mood_report_max_streak(days: list[date]) -> int:
        if not days:
            return 0
        unique = sorted(set(days))
        best = cur = 1
        for i in range(1, len(unique)):
            if unique[i] - unique[i - 1] == timedelta(days=1):
                cur += 1
                best = max(best, cur)
            else:
                cur = 1
        return best

    @staticmethod
    def _mood_report_current_streak(days: list[date], today: date) -> int:
        day_set = set(days)
        if not day_set:
            return 0
        cursor = today
        if cursor not in day_set:
            cursor = today - timedelta(days=1)
            if cursor not in day_set:
                return 0
        streak = 0
        while cursor in day_set:
            streak += 1
            cursor -= timedelta(days=1)
        return streak

    async def upload_daily_mood_report(
        self, user_id: uuid.UUID, payload: DailyMoodReportUpload
    ) -> dict:
        if not self.mood_report_repo:
            raise BusinessException("心情报告服务未就绪", 500)
        profile = await self.get_profile(user_id)
        moments = await self.list_today_moments(user_id)
        since = date.today() - timedelta(days=6)
        recent_reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        recent_moments = await self.moment_repo.list_by_user_since(user_id, since)
        data = await self.mood_report_service.generate_report(
            moments=moments,
            category_filter=payload.category_filter,
            profile_mood=profile.today_mood,
        )
        mood_counts_today: dict[str, int] = {}
        for m in moments:
            from app.config.emotion_catalog import effective_emotion_for_moment

            emotion = effective_emotion_for_moment(m)
            mood_counts_today[emotion.emotion_id] = (
                mood_counts_today.get(emotion.emotion_id, 0) + 1
            )
        reports_for_obs = [r for r in recent_reports if r.report_date != date.today()]
        reports_for_obs.append(
            SimpleNamespace(
                report_date=date.today(),
                concern_level=data["concern_level"],
                mood_counts=mood_counts_today,
                category_breakdown=data["category_breakdown"],
                risk_flags=data["risk_flags"],
                growth_insight=data.get("growth_insight") or {},
                dismissed_risk_moment_ids=[],
                moment_count=len(moments),
            )
        )
        observation = await self.observation_svc.analyze_period_with_ai(
            reports_for_obs,
            recent_moments,
            anchor_date=date.today(),
            days=7,
        )
        entity = DailyMoodReport(
            user_id=user_id,
            report_date=date.today(),
            category_filter=payload.category_filter,
            moment_count=data["moment_count"],
            mood_counts=data["mood_counts"],
            radar_scores=data["radar_scores"],
            category_breakdown=data["category_breakdown"],
            concern_level=data["concern_level"],
            risk_flags=data["risk_flags"],
            attention_highlights=data["attention_highlights"],
            insight_summary=data["insight_summary"],
            warm_suggestion=data["warm_suggestion"],
            ai_generated=data["ai_generated"],
            growth_insight=data.get("growth_insight") or {},
            growth_observation=observation,
        )
        await self.mood_report_repo.upsert(entity)
        await self.refresh_growth_state(user_id)
        return {
            "report_date": data["report_date"],
            "category_filter": data["category_filter"],
            "mood_counts": data["mood_counts"],
            "radar_scores": data["radar_scores"],
            "moment_count": data["moment_count"],
            "insight_summary": data["insight_summary"],
            "warm_suggestion": data["warm_suggestion"],
            "concern_label": USER_CONCERN_LABEL.get(data["concern_level"], "状态平稳"),
            "ai_generated": data["ai_generated"],
            "analysis_source": data.get("analysis_source", "unknown"),
            "uploaded_at": data["uploaded_at"],
            "weekly_hint": observation.get("weekly_hint") or "",
            "weekly_trend_label": (observation.get("emotion_trend") or {}).get("label") or "",
        }

    async def get_weekly_summary(self, user_id: uuid.UUID, *, days: int = 7) -> dict:
        profile = await self.get_profile(user_id)
        companion_name = display_name_for_role(
            profile.companion_role_id,
            legacy_gender=profile.gender,
        )
        if not self.mood_report_repo:
            return {
                "weekly_hint": f"继续记录，{companion_name}会更懂你的节奏～",
                "trend_label": "稳定",
                "disclaimer": DISCLAIMER,
            }
        since = date.today() - timedelta(days=max(days - 1, 0))
        reports = await self.mood_report_repo.list_by_user_since(user_id, since)
        moments = await self.moment_repo.list_by_user_since(user_id, since)
        observation = await self.observation_svc.analyze_period_with_ai(
            reports,
            moments,
            anchor_date=date.today(),
            days=days,
            companion_name=companion_name,
        )
        return {
            "weekly_hint": observation.get("weekly_hint") or "",
            "trend_label": (observation.get("emotion_trend") or {}).get("label") or "稳定",
            "disclaimer": observation.get("disclaimer") or "",
        }

    async def delete_moment(self, user_id: uuid.UUID, moment_id: uuid.UUID) -> None:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权删除", 404)
        self._ensure_moment_editable(moment)
        deleted_date = moment.moment_date
        await self._revert_moment_user_xp_grant(user_id, moment)
        deleted = await self.moment_repo.delete_by_id_and_user(moment_id, user_id)
        if not deleted:
            raise BusinessException("日常不存在或无权删除", 404)
        self.moment_photos.delete_moment_dir(user_id, moment_id)
        self.moment_voice.delete_voice_file(moment.voice_url)
        await self.refresh_growth_state(user_id)
        await self._sync_mood_report_after_moment_delete(user_id, deleted_date)

    async def _sync_mood_report_after_moment_delete(
        self, user_id: uuid.UUID, target_date: date
    ) -> None:
        if not self.mood_report_repo:
            return
        remaining = await self.moment_repo.list_by_user_and_date(user_id, target_date)
        if remaining:
            return
        await self.mood_report_repo.delete_by_user_and_date(user_id, target_date)

    async def upload_moment_photo(
        self,
        user_id: uuid.UUID,
        moment_id: uuid.UUID,
        upload,
    ) -> DailyMoment:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        self._ensure_moment_editable(moment)
        photos = list(moment.photos or [])
        meta = await self.moment_photos.save_upload(
            user_id=user_id,
            moment_id=moment_id,
            upload=upload,
            existing_count=len(photos),
        )
        photos.append(meta)
        moment.photos = photos
        return await self.moment_repo.save(moment)

    async def delete_moment_photo(
        self,
        user_id: uuid.UUID,
        moment_id: uuid.UUID,
        photo_id: str,
    ) -> DailyMoment:
        moment = await self.moment_repo.get_by_id_and_user(moment_id, user_id)
        if not moment:
            raise BusinessException("日常不存在或无权修改", 404)
        self._ensure_moment_editable(moment)
        photos = list(moment.photos or [])
        kept: list[dict] = []
        removed_filename: str | None = None
        for item in photos:
            if str(item.get("id")) == photo_id:
                removed_filename = str(item.get("filename") or "")
                continue
            kept.append(item)
        if removed_filename is None:
            raise BusinessException("照片不存在", 404)
        self.moment_photos.delete_photo_file(
            user_id=user_id,
            moment_id=moment_id,
            filename=removed_filename,
        )
        moment.photos = kept
        return await self.moment_repo.save(moment)
