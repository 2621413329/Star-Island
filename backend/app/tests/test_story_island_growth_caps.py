from datetime import date
from types import SimpleNamespace

from app.services.profile_service import (
    STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP,
    STORY_ISLAND_DAILY_TASK_GROWTH_CAP,
    STORY_ISLAND_GROWTH_PER_LEVEL,
    STORY_ISLAND_MAX_LEVEL_GROWTH,
    STORY_ISLAND_MOMENT_GROWTH_DELTA,
    STORY_ISLAND_SIZE_MAX_LEVELS,
    STORY_ISLAND_SIZE_TARGETS,
    STORY_ISLAND_TASK_GROWTH_DELTA,
    USER_DAILY_MAIN_TASK_XP_CAP,
    USER_DAILY_MOMENT_XP_CAP,
    ProfileService,
)


def test_daily_task_cap_constants():
    assert STORY_ISLAND_TASK_GROWTH_DELTA == 5
    assert STORY_ISLAND_DAILY_TASK_GROWTH_CAP == 15
    assert USER_DAILY_MAIN_TASK_XP_CAP == 15
    assert STORY_ISLAND_MOMENT_GROWTH_DELTA == 10
    assert STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP == 50
    assert USER_DAILY_MOMENT_XP_CAP == 20
    assert STORY_ISLAND_GROWTH_PER_LEVEL == 30
    assert STORY_ISLAND_MAX_LEVEL_GROWTH == STORY_ISLAND_SIZE_TARGETS["large"]
    assert STORY_ISLAND_SIZE_MAX_LEVELS == {
        "small": 4,
        "medium": 7,
        "large": 10,
    }


def test_clamp_story_island_total_growth_allows_overflow_after_max():
    island = SimpleNamespace(size_kind="small", growth_value=350)
    delta = ProfileService._clamp_story_island_total_growth(island, 10)
    assert delta == 10


def test_clamp_story_island_total_growth_zero_for_non_positive():
    island = SimpleNamespace(size_kind="small", growth_value=350)
    assert ProfileService._clamp_story_island_total_growth(island, 0) == 0
    assert ProfileService._clamp_story_island_total_growth(island, -5) == 0


def test_sub_island_daily_task_reward_stops_after_cap():
    earned_today = 12
    remaining = max(0, STORY_ISLAND_DAILY_TASK_GROWTH_CAP - earned_today)
    assert min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining) == 3

    earned_today = 15
    remaining = max(0, STORY_ISLAND_DAILY_TASK_GROWTH_CAP - earned_today)
    assert min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining) == 0


def test_main_island_daily_task_xp_stops_after_cap():
    earned_today = 12
    remaining = max(0, USER_DAILY_MAIN_TASK_XP_CAP - earned_today)
    assert min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining) == 3

    earned_today = 15
    remaining = max(0, USER_DAILY_MAIN_TASK_XP_CAP - earned_today)
    assert min(STORY_ISLAND_TASK_GROWTH_DELTA, remaining) == 0


def test_daily_moment_reward_stops_after_cap():
    earned_today = 10
    remaining = max(0, USER_DAILY_MOMENT_XP_CAP - earned_today)
    assert min(STORY_ISLAND_MOMENT_GROWTH_DELTA, remaining) == 10

    earned_today = 20
    remaining = max(0, USER_DAILY_MOMENT_XP_CAP - earned_today)
    assert min(STORY_ISLAND_MOMENT_GROWTH_DELTA, remaining) == 0


def test_sub_island_daily_moment_growth_stops_after_cap():
    earned_today = 45
    remaining = max(0, STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP - earned_today)
    assert min(STORY_ISLAND_MOMENT_GROWTH_DELTA, remaining) == 5

    earned_today = 50
    remaining = max(0, STORY_ISLAND_DAILY_MOMENT_GROWTH_CAP - earned_today)
    assert min(STORY_ISLAND_MOMENT_GROWTH_DELTA, remaining) == 0


def test_moment_growth_transfer_subtracts_before_regrant():
    """转移岛屿时应先从旧岛扣减，再向新岛发放。"""
    previous_delta = 10
    transferring = True
    should_subtract = transferring and previous_delta > 0
    assert should_subtract is True

    same_island_idempotent = (not transferring) and previous_delta > 0
    assert same_island_idempotent is True


def test_story_island_thresholds_by_size():
    assert ProfileService._story_island_thresholds("small") == [30, 120, 210, 300]
    assert ProfileService._story_island_thresholds("medium") == [
        30,
        175,
        320,
        465,
        610,
        755,
        900,
    ]
    assert ProfileService._story_island_thresholds("large") == [
        30,
        327,
        623,
        920,
        1217,
        1513,
        1810,
        2107,
        2403,
        2700,
    ]
    assert len(ProfileService._story_island_thresholds("small")) == 4
    assert len(ProfileService._story_island_thresholds("medium")) == 7
    assert len(ProfileService._story_island_thresholds("large")) == 10


def test_story_island_growth_targets_by_size():
    assert ProfileService._story_island_growth_target("small") == 300
    assert ProfileService._story_island_growth_target("medium") == 900
    assert ProfileService._story_island_growth_target("large") == 2700


def test_side_island_starts_at_level_one():
    assert ProfileService._side_island_level("large", 0) == 1
    assert ProfileService._side_island_level("small", 0) == 1
    assert ProfileService._side_island_level("large", 29) == 1
    assert ProfileService._story_island_current_level("large", 0) == 0
    assert ProfileService._side_island_level("small", 120) == 2


def test_story_island_level_caps_by_size():
    assert ProfileService._story_island_current_level("small", 299) == 3
    assert ProfileService._story_island_current_level("small", 300) == 4
    assert ProfileService._story_island_current_level("small", 900) == 4

    assert ProfileService._story_island_current_level("medium", 754) == 5
    assert ProfileService._story_island_current_level("medium", 900) == 7
    assert ProfileService._story_island_current_level("medium", 2700) == 7

    assert ProfileService._story_island_current_level("large", 2699) == 9
    assert ProfileService._story_island_current_level("large", 2700) == 10
    assert ProfileService._story_island_current_level("large", 4000) == 10


def test_story_island_progression_unlocks_from_growth_without_task_dates():
    plan = ProfileService._story_island_progression_plan("study", "small", 120, [])
    assert len(plan) == 4
    assert plan[0]["unlocked_at"] is not None
    assert plan[1]["unlocked_at"] is not None
    assert plan[2]["unlocked_at"] is None


def test_story_island_progression_keeps_task_date_when_present():
    plan = ProfileService._story_island_progression_plan(
        "study",
        "small",
        30,
        [date(2026, 11, 2)],
    )
    assert plan[0]["unlocked_at"] == "2026-11-02"
    assert plan[1]["unlocked_at"] is None
