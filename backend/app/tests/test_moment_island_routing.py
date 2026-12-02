import uuid

from app.models.growth_tag import GrowthTag, GrowthTagCategory
from app.models.story_island import StoryIsland
from app.services.moment_analysis_service import MomentAnalysisService
from app.services.profile_service import ProfileService


def _category(category_id: str, label: str, tags: list[str]) -> GrowthTagCategory:
    category = GrowthTagCategory(
        id=category_id,
        label=label,
        icon="label",
        color="#78909C",
        sort_order=0,
        is_active=True,
    )
    category.tags = [
        GrowthTag(
            id=f"{category_id}_{index}",
            category_id=category_id,
            label=tag,
            sort_order=index,
            is_active=True,
        )
        for index, tag in enumerate(tags)
    ]
    return category


def _catalog():
    service = MomentAnalysisService()
    categories = [
        _category("finance", "财务", ["投资", "理财", "工资"]),
        _category("work", "工作", ["加班"]),
        _category("life", "生活", ["日常"]),
        _category("emotion", "情绪", ["开心"]),
    ]
    return service, service.build_catalog(categories)


def _catalog_with_health():
    service = MomentAnalysisService()
    categories = [
        _category("work", "工作", ["加班"]),
        _category("health", "健康", ["跑步", "健身"]),
        _category("life", "生活", ["日常", "美食", "休闲"]),
    ]
    return service, service.build_catalog(categories)


def test_wealth_repetition_overrides_life_fallback():
    service, catalog = _catalog()
    fallback = service._fallback("生活", catalog)
    aligned = service._align_with_note(fallback, "财富财富财富", catalog)
    assert aligned.primary_tag == "财务"


def test_model_alias_wealth_becomes_finance():
    service, catalog = _catalog()
    result = service._normalize(
        {
            "primary_tag": "财富",
            "secondary_tags": ["投资"],
            "emotion": "满足",
            "growth_points": [],
        },
        catalog,
    )
    assert result.primary_tag == "财务"
    assert result.secondary_tags == ["投资"]


def test_single_wealth_word_overrides_generic_life():
    service, catalog = _catalog()
    fallback = service._fallback("生活", catalog)
    aligned = service._align_with_note(fallback, "财富", catalog)
    assert aligned.primary_tag == "财务"


def test_secondary_label_as_primary_keeps_its_category():
    service, catalog = _catalog_with_health()
    result = service._normalize(
        {
            "primary_tag": "跑步",
            "secondary_tags": ["跑步"],
            "emotion": "满足",
            "growth_points": [],
        },
        catalog,
    )
    assert result.primary_tag == "健康"
    assert result.secondary_tags == ["跑步"]


def test_life_primary_is_replaced_when_secondary_belongs_elsewhere():
    service, catalog = _catalog_with_health()
    result = service._normalize(
        {
            "primary_tag": "生活",
            "secondary_tags": "跑步、健身",
            "emotion": "平静",
            "growth_points": [],
        },
        catalog,
    )
    assert result.primary_tag == "健康"
    assert result.secondary_tags == ["跑步", "健身"]


def test_meeting_word_overrides_life_fallback():
    service, catalog = _catalog_with_health()
    fallback = service._fallback("生活", catalog)
    aligned = service._align_with_note(fallback, "今天开会讨论了进度", catalog)
    assert aligned.primary_tag == "工作"


def test_badminton_maps_to_existing_fitness_tag():
    service, catalog = _catalog_with_health()
    modeled = service._normalize(
        {
            "primary_tag": "生活",
            "secondary_tags": ["休闲"],
            "emotion": "开心",
            "growth_points": [],
        },
        catalog,
    )
    aligned = service._align_with_note(modeled, "今天羽毛球打得很爽", catalog)
    assert aligned.primary_tag == "健康"
    assert "健身" in aligned.secondary_tags
    assert "休闲" not in aligned.secondary_tags


def test_burger_maps_to_existing_food_tag():
    service, catalog = _catalog_with_health()
    modeled = service._normalize(
        {
            "primary_tag": "生活",
            "secondary_tags": ["汉堡"],
            "emotion": "满足",
            "growth_points": [],
        },
        catalog,
    )
    assert modeled.secondary_tags == []
    aligned = service._align_with_note(modeled, "今天中午吃了一个汉堡", catalog)
    assert aligned.primary_tag == "生活"
    assert aligned.secondary_tags == ["美食"]


def test_life_story_stays_life_when_secondaries_match():
    service, catalog = _catalog_with_health()
    result = service._normalize(
        {
            "primary_tag": "生活",
            "secondary_tags": ["日常"],
            "emotion": "平静",
            "growth_points": [],
        },
        catalog,
    )
    assert result.primary_tag == "生活"
    assert "日常" in result.secondary_tags


def test_work_story_keeps_model_tag_when_wealth_is_only_mentioned_once():
    service, catalog = _catalog()
    modeled = service._normalize(
        {
            "primary_tag": "工作",
            "secondary_tags": ["加班"],
            "emotion": "平静",
            "growth_points": [],
        },
        catalog,
    )
    aligned = service._align_with_note(modeled, "今天开会谈到财富", catalog)
    assert aligned.primary_tag == "工作"


def test_story_island_pick_skips_growth_main():
    user_id = uuid.uuid4()
    main = StoryIsland(
        user_id=user_id,
        category_id="life",
        name="主岛",
        sort_order=-100,
        background_config={"is_growth_main": True},
    )
    life = StoryIsland(
        user_id=user_id,
        category_id="life",
        name="生活岛",
        sort_order=10,
        background_config={},
    )
    assert ProfileService._prefer_story_island([main, life]) is life
    assert ProfileService._prefer_story_island([main]) is None
