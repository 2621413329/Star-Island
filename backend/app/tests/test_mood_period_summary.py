"""周期心情总体总结服务测试。"""

from datetime import date, timedelta

import pytest

from app.services.mood_period_summary_service import (
    PERIOD_SUMMARY_PROMPT_MONTH,
    PERIOD_SUMMARY_PROMPT_YEAR,
    MoodPeriodSummaryService,
    _clean_summary,
    _companion_voice,
    _content_block,
    _looks_complete_summary,
    _rule_summary,
    _usable_summary,
)


def _moment(emotion: str, moment_date: date, category: str = "学习", note: str = ""):
    from types import SimpleNamespace

    return SimpleNamespace(
        emotion_tag=emotion,
        moment_date=moment_date,
        event_tags=[category],
        primary_tag=category,
        ai_emotion=None,
        note=note,
        speech_text=None,
    )


def test_rule_summary_empty():
    text = _rule_summary(
        period="month",
        total=0,
        mood_counts={"happy": 0, "calm": 0, "thinking": 0, "sad": 0, "angry": 0},
        category_breakdown={},
        category_filter=None,
    )
    assert "本月" in text
    assert _looks_complete_summary(text)


def test_clean_summary_trims_at_sentence_boundary():
    long_text = "第一句内容。" + ("中间内容" * 40) + "最后一句完整结束。"
    cleaned = _clean_summary(long_text, hard_cap=80)
    assert cleaned.endswith("。")
    assert len(cleaned) <= 80


def test_incomplete_summary_detected():
    assert not _looks_complete_summary("今天你在学习和生活里都有变化，偶尔的失")
    assert not _looks_complete_summary("今天整体比较平稳")
    assert _looks_complete_summary("今天整体比较平稳。")


def test_usable_summary_repairs_missing_period_and_keeps_last_sentence():
    assert _usable_summary("今天整体比较平稳") == "今天整体比较平稳。"
    assert (
        _usable_summary("今天你把节奏稳住了。后面还有半句没写完")
        == "今天你把节奏稳住了。"
    )
    assert _usable_summary("太短") is None
    assert _usable_summary("今天你在学习和生活里都有变化，偶尔的失") is None


def test_rule_summary_with_data():
    text = _rule_summary(
        period="week",
        total=10,
        mood_counts={
            "happy": 2,
            "calm": 3,
            "thinking": 4,
            "sad": 1,
            "angry": 0,
        },
        category_breakdown={"家庭": 5, "学习": 3},
        category_filter=None,
    )
    assert "本周" in text
    assert _looks_complete_summary(text)


def test_month_and_year_prompts_use_companion_voice():
    month = PERIOD_SUMMARY_PROMPT_MONTH.format(
        companion_name="小光宝",
        voice=_companion_voice("小光宝"),
        stats_line="周期本月",
        content_block="06-01 [工作/平静] 开会",
    )
    year = PERIOD_SUMMARY_PROMPT_YEAR.format(
        companion_name="小星仔",
        voice=_companion_voice("小星仔"),
        stats_line="周期本年度",
        content_block="03-02 [学业/开心] 交了作业",
    )
    assert "420" in month
    assert "没说完" in month
    assert "640" in year
    assert "捡进口袋" in year
    assert "整体平稳" not in month
    assert "整体平稳" not in year


def test_content_block_includes_notes():
    today = date(2026, 6, 12)
    moments = [
        _moment("calm", today, "学习", note="完成了期末复习计划"),
        _moment("thinking", today - timedelta(days=1), "工作", note="项目汇报"),
    ]
    block = _content_block(moments)
    assert "完成了期末复习计划" in block
    assert "项目汇报" in block


def test_rule_summary_mentions_content():
    today = date(2026, 6, 12)
    moments = [
        _moment("calm", today, "学习", note="完成了期末复习计划"),
    ]
    text = _rule_summary(
        period="today",
        total=1,
        mood_counts={
            "kai_xin": 0,
            "ping_jing": 1,
            "jiao_lv": 0,
            "ya_li": 0,
            "xing_fen": 0,
            "gan_dong": 0,
            "shi_luo": 0,
            "fen_nu": 0,
            "zi_wo_jue_cha": 0,
            "shen_ti_guan_huai": 0,
        },
        category_breakdown={"学习": 1},
        category_filter=None,
        moments=moments,
    )
    assert "完成了期末复习计划" in text


@pytest.mark.asyncio
async def test_build_summary_aggregates_period():
    today = date(2026, 6, 12)
    moments = [
        _moment("thinking", today, "家庭"),
        _moment("calm", today - timedelta(days=3), "学习"),
        _moment("sad", today - timedelta(days=20), "朋友"),
    ]
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(moments, period="month", today=today)
    assert result["total_moments"] == 2
    assert result["mood_counts"]["thinking"] == 1
    assert result["mood_counts"]["calm"] == 1
    assert "还没有心情记录" in result["summary"]
    assert result["ai_generated"] is False
    assert _looks_complete_summary(result["summary"])


@pytest.mark.asyncio
async def test_build_summary_category_filter():
    today = date(2026, 6, 12)
    moments = [
        _moment("thinking", today, "家庭"),
        _moment("calm", today, "学习"),
    ]
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(
        moments,
        period="today",
        category_filter="家庭",
        today=today,
    )
    assert result["total_moments"] == 1
    assert result["dominant_mood"] == "thinking"
    assert "还没有心情记录" in result["summary"]
    assert result["ai_generated"] is False


@pytest.mark.asyncio
async def test_empty_content_does_not_call_model(monkeypatch):
    called = False

    async def unexpected_generate(*args, **kwargs):
        nonlocal called
        called = True
        return "这段时间你过得很充实。"

    monkeypatch.setattr(
        "app.services.mood_period_summary_service.settings.QWEN_API_KEY",
        "test-key",
    )
    monkeypatch.setattr(
        "app.services.mood_period_summary_service.QwenLLMProvider.generate",
        unexpected_generate,
    )
    today = date(2026, 6, 12)
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(
        [_moment("calm", today, "学习")],
        period="today",
        today=today,
    )
    assert called is False
    assert result["summary"] == "今天还没有心情记录，记下故事后这里会出现总结～"
    assert result["ai_generated"] is False


@pytest.mark.asyncio
async def test_build_summary_with_note_keeps_content():
    today = date(2026, 6, 12)
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(
        [_moment("calm", today, "学习", note="完成了期末复习计划")],
        period="today",
        today=today,
    )
    assert "完成了期末复习计划" in result["summary"]
    assert "还没有心情记录" not in result["summary"]
    assert result["can_retry"] is False


@pytest.mark.asyncio
async def test_timeout_keeps_rule_text_and_can_retry(monkeypatch):
    async def timed_out(*args, **kwargs):
        raise TimeoutError()

    monkeypatch.setattr(
        "app.services.mood_period_summary_service.settings.QWEN_API_KEY",
        "test-key",
    )
    monkeypatch.setattr(
        "app.services.mood_period_summary_service.QwenLLMProvider.generate",
        timed_out,
    )
    today = date(2026, 6, 12)
    moments = [_moment("calm", today, "学习", note="完成了期末复习计划")]
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(moments, period="today", today=today)
    assert result["can_retry"] is True
    assert result["ai_generated"] is False
    assert "完成了期末复习计划" in result["summary"]
    again = await svc.build_summary(
        moments,
        period="today",
        today=today,
        attempt=2,
    )
    assert again["can_retry"] is False
    assert again["ai_generated"] is False
    assert "完成了期末复习计划" in again["summary"]
    assert again["summary"].endswith("～")


@pytest.mark.asyncio
async def test_incomplete_model_text_uses_rule_summary(monkeypatch):
    async def incomplete(*args, **kwargs):
        return "偶尔的失"

    monkeypatch.setattr(
        "app.services.mood_period_summary_service.settings.QWEN_API_KEY",
        "test-key",
    )
    monkeypatch.setattr(
        "app.services.mood_period_summary_service.QwenLLMProvider.generate",
        incomplete,
    )
    today = date(2026, 6, 12)
    moments = [_moment("calm", today, "学习", note="完成了期末复习计划")]
    svc = MoodPeriodSummaryService()
    result = await svc.build_summary(moments, period="today", today=today)
    assert result["can_retry"] is False
    assert result["ai_generated"] is False
    assert "完成了期末复习计划" in result["summary"]
