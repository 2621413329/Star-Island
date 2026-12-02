"""周期心情总体总结：仅传聚合统计给 AI，节省 token。"""

from __future__ import annotations

import asyncio
import re
from datetime import date, timedelta
from typing import Any

from loguru import logger

from app.config.emotion_catalog import (
    EMOTION_LABELS,
    EMOTION_LEGACY_MOOD,
    LEGACY_MOOD_LABELS,
    dominant_emotion_by_count,
    effective_emotion_for_moment,
)
from app.core.config import settings
from app.models.profile import DailyMoment
from app.rag.qwen_provider import QwenLLMProvider

CATEGORY_LABELS = {
    "学习": "学业",
    "朋友": "朋友",
    "运动": "运动",
    "家庭": "家庭",
    "兴趣": "兴趣",
    "其它": "其它",
}

PERIOD_LABELS = {
    "today": "今天",
    "week": "本周",
    "month": "本月",
    "year": "本年度",
}

MAX_SUMMARY_LEN = 140
MAX_SUMMARY_HARD_CAP = 320
MAX_CONTENT_ITEMS = 10
MAX_NOTE_SNIPPET = 40
LONG_SUMMARY_HARD_CAP = 1400
LONG_CONTENT_ITEMS = 24
LONG_NOTE_SNIPPET = 140
AI_CALL_TIMEOUT_SEC = 30.0
LONG_AI_CALL_TIMEOUT_SEC = 45.0

_SUMMARY_ENDINGS = frozenset("。！？…～")
_INCOMPLETE_TAIL_RE = re.compile(
    r"[，、；：的了在和与及而但且若就把被给会让将要可能或者失]$"
)

PERIOD_SUMMARY_PROMPT = """你是用户的成长伙伴「{companion_name}」，刚看完对方这一段时间留下的心情记录。
请用伙伴的口吻写一段总体心情总结，像在轻声告诉对方你看见了什么。
要求：
- 纯中文，120到160字，写成一段完整的话
- 先点出日常摘要里真实出现的生活主题或具体小事，再轻轻带过情绪起伏
- 最后给一句真诚的肯定，看见对方愿意记录、调整或照顾自己
- 不要罗列感受词和数字，不要编造摘要里没有的事
- 不要说教，不要医学诊断，不要出现「AI」「总结如下」「作为助手」
- 以句号、问号或波浪号收束，不加标题、引号和列表
统计：{stats_line}
日常摘要：
{content_block}
只输出总结正文。"""

_COMPANION_VOICES = {
    "小星仔": "你是小星仔。说话像把今天的小事一颗颗捡进口袋，句子短，带一点热乎的劲。你会指出对方其实做成了哪一步，而不是只说「辛苦了」。",
    "小光宝": "你是小光宝。说话像先把对方没说完的那句听完，再轻轻擦亮。不催，句子软一点。你会点出日记里藏着、但没有写满的感受。",
    "小愿": "你是小愿。你把反复出现的愿望收起来，告诉对方这一步离那个愿望近了多少。语气稳，像在旁边看着愿望慢慢长出来。",
    "小梦": "你是小梦。你把还没实现的念头指出来，像夜里替对方保管着。不要把梦想说成已经完成，只说它还在，而且日记里已经露出了一点影子。",
}


def _companion_voice(name: str) -> str:
    return _COMPANION_VOICES.get(name, _COMPANION_VOICES["小星仔"])


_LONG_SUMMARY_RULES = """
要求：
- 纯中文，写成两到三段完整的话，段与段之间空一行
- 只用日常摘要里真实出现的日期和说法，不要编造没有写过的人、地点和结果
- 不要罗列感受词和条数，不要写成汇报或年终评语
- 不要说教，不要医学诊断，不要出现「AI」「总结如下」「作为助手」
- 不要用这些套话收尾：整体平稳、有起有落、值得肯定、照顾自己、轻轻安放、认真生活的证据
- 以句号、问号或波浪号收束，不加标题、引号和列表
口气：
{voice}
统计只供你心里有数，不要把数字抄进正文：
{stats_line}
日常摘要：
{content_block}
只输出总结正文。"""

PERIOD_SUMMARY_PROMPT_MONTH = """你是「{companion_name}」，这个月就住在对方旁边，刚把这个月的日记按时间读完。
请写信一样告诉对方：这个月是怎么走过来的。
先用一句抓住贯穿这个月的那条线，比如一件一直压着的事、一段关系、或身体和作息的变化。
接着按时间写三到五件日记里真正发生的事，保留对方自己的用词，并写出月初和月末有没有不一样。
最后只留一句你这个月记住的话，要落在某一件具体的事上。
字数 420 到 560。
""" + _LONG_SUMMARY_RULES

PERIOD_SUMMARY_PROMPT_YEAR = """你是「{companion_name}」，陪对方过完了这一年，刚把全年日记按时间读完。
请把这一年写成一条能走回去的路，而不是一份更长的月报。
开头用一句把这一年叫出来，让人知道这一年主要在忙什么、人在哪里、心里挂着谁。
中间按时间写成三个阶段。每个阶段只写一件最能代表那段日子的事，用日记里的日期和原话，并写出这一段和上一段有什么不同。
结尾说这一年留下了什么：一个还在的愿望、一个已经不一样的习惯，或一句你舍不得丢掉的话。不要评价对方这一年及格不及格。
字数 640 到 860。
""" + _LONG_SUMMARY_RULES


def _looks_complete_summary(text: str) -> bool:
    cleaned = re.sub(r"\s+", "", (text or "").strip())
    if len(cleaned) < 8:
        return False
    if cleaned[-1] not in _SUMMARY_ENDINGS:
        return False
    if _INCOMPLETE_TAIL_RE.search(cleaned):
        return False
    return True


def _is_long_period(period: str) -> bool:
    return period in ("month", "year")


def _usable_summary(raw: str, *, hard_cap: int = MAX_SUMMARY_HARD_CAP) -> str | None:
    """能成句就用模型原文；缺句号时补上，半句则截到上一句。"""
    cleaned = _clean_summary(
        re.sub(r"^[\"'「」]+|[\"'「」]+$", "", (raw or "").strip()),
        hard_cap=hard_cap,
    )
    if len(cleaned) >= 8 and _looks_complete_summary(cleaned):
        return cleaned
    for index in range(len(cleaned) - 1, 7, -1):
        if cleaned[index] not in _SUMMARY_ENDINGS:
            continue
        candidate = cleaned[: index + 1]
        if _looks_complete_summary(candidate):
            return candidate
    if len(cleaned) >= 8 and not _INCOMPLETE_TAIL_RE.search(cleaned):
        finished = f"{cleaned}。"
        if _looks_complete_summary(finished):
            return finished
    return None


def _clean_summary(text: str, *, hard_cap: int = MAX_SUMMARY_HARD_CAP) -> str:
    paragraphs = [
        re.sub(r"\s+", "", block)
        for block in re.split(r"\n\s*\n", (text or "").strip())
    ]
    paragraphs = [block for block in paragraphs if block]
    cleaned = "\n\n".join(paragraphs)
    if len(cleaned) <= hard_cap:
        return cleaned
    chunk = cleaned[:hard_cap]
    for i in range(len(chunk) - 1, max(0, len(chunk) - 96), -1):
        if chunk[i] in _SUMMARY_ENDINGS:
            return chunk[: i + 1]
    return chunk


def _period_start(period: str, today: date) -> date:
    if period == "week":
        return today - timedelta(days=today.weekday())
    if period == "month":
        return today.replace(day=1)
    if period == "year":
        return today.replace(month=1, day=1)
    return today


def _moment_category(moment: DailyMoment) -> str | None:
    primary = (getattr(moment, "primary_tag", None) or "").strip()
    if primary:
        return primary
    if moment.event_tags:
        return moment.event_tags[0]
    return None


def _filter_moments(
    moments: list[DailyMoment],
    *,
    period: str,
    today: date,
    category_filter: str | None,
) -> list[DailyMoment]:
    since = _period_start(period, today)
    filtered = [
        m
        for m in moments
        if since <= m.moment_date <= today
    ]
    if not category_filter:
        return filtered
    return [
        m
        for m in filtered
        if m.primary_tag == category_filter
        or (m.event_tags and m.event_tags[0] == category_filter)
    ]


def _aggregate(
    moments: list[DailyMoment],
) -> tuple[dict[str, int], dict[str, int]]:
    mood_counts = {k: 0 for k in EMOTION_LABELS}
    category_breakdown: dict[str, int] = {}
    for m in moments:
        emotion = effective_emotion_for_moment(m)
        mood_counts[emotion.emotion_id] = mood_counts.get(emotion.emotion_id, 0) + 1
        category = _moment_category(m)
        if category:
            category_breakdown[category] = category_breakdown.get(category, 0) + 1
    return mood_counts, category_breakdown


def _legacy_counts_from_emotion_counts(counts: dict[str, int]) -> dict[str, int]:
    legacy = {k: 0 for k in LEGACY_MOOD_LABELS}
    for emotion_id, count in counts.items():
        if count <= 0:
            continue
        legacy_id = EMOTION_LEGACY_MOOD.get(emotion_id, emotion_id)
        legacy[legacy_id] = legacy.get(legacy_id, 0) + count
    return legacy


def _moment_text(moment: DailyMoment) -> str:
    return re.sub(r"\s+", " ", ((moment.note or moment.speech_text or "").strip()))


def _has_summarizable_content(moments: list[DailyMoment]) -> bool:
    return any(_moment_text(moment) for moment in moments)


def _empty_record_summary(period: str) -> str:
    period_label = PERIOD_LABELS.get(period, period)
    return _clean_summary(f"{period_label}还没有心情记录，记下故事后这里会出现总结～")


def _content_block(moments: list[DailyMoment], *, period: str = "today") -> str:
    item_limit = LONG_CONTENT_ITEMS if _is_long_period(period) else MAX_CONTENT_ITEMS
    snippet_limit = LONG_NOTE_SNIPPET if _is_long_period(period) else MAX_NOTE_SNIPPET
    lines: list[str] = []
    sorted_moments = sorted(
        moments,
        key=lambda m: (m.moment_date, getattr(m, "created_at", m.moment_date)),
        reverse=True,
    )
    for moment in sorted_moments:
        text = _moment_text(moment)
        if not text:
            continue
        tag = _moment_category(moment) or "日常"
        emotion = effective_emotion_for_moment(moment)
        em_label = (moment.ai_emotion or emotion.label).strip()
        snippet = (
            text
            if len(text) <= snippet_limit
            else text[:snippet_limit] + "…"
        )
        date_str = moment.moment_date.strftime("%m-%d")
        lines.append(f"{date_str} [{tag}/{em_label}] {snippet}")
        if len(lines) >= item_limit:
            break
    return "\n".join(lines) if lines else "（暂无文字摘要）"


def _content_snippets_for_rule(
    moments: list[DailyMoment],
    limit: int = 2,
    snippet_len: int = 18,
) -> str:
    parts: list[str] = []
    sorted_moments = sorted(
        moments,
        key=lambda m: (m.moment_date, getattr(m, "created_at", m.moment_date)),
        reverse=True,
    )
    for moment in sorted_moments:
        text = _moment_text(moment)
        if not text:
            continue
        tag = _moment_category(moment) or "日常"
        snippet = text if len(text) <= snippet_len else text[:snippet_len] + "…"
        parts.append(f"{tag}「{snippet}」")
        if len(parts) >= limit:
            break
    return "，".join(parts)


def _stats_line(
    *,
    period: str,
    total: int,
    mood_counts: dict[str, int],
    category_breakdown: dict[str, int],
    category_filter: str | None,
) -> str:
    period_label = PERIOD_LABELS.get(period, period)
    mood_parts = [
        f"{EMOTION_LABELS[k]}{v}"
        for k, v in mood_counts.items()
        if v > 0
    ]
    mood_str = " ".join(mood_parts) if mood_parts else "无"
    top_cats = sorted(category_breakdown.items(), key=lambda x: -x[1])[:3]
    cat_str = (
        " ".join(
            f"{CATEGORY_LABELS.get(k, k)}{v}" for k, v in top_cats
        )
        if top_cats
        else "无"
    )
    filter_note = (
        f"筛选{CATEGORY_LABELS.get(category_filter, category_filter)}"
        if category_filter
        else ""
    )
    return (
        f"周期{period_label} 共{total}条 {filter_note} "
        f"心情:{mood_str} 标签:{cat_str}"
    ).strip()


def _rule_summary(
    *,
    period: str,
    total: int,
    mood_counts: dict[str, int],
    category_breakdown: dict[str, int],
    category_filter: str | None,
    moments: list[DailyMoment] | None = None,
) -> str:
    period_label = PERIOD_LABELS.get(period, period)
    if total == 0 or (
        moments is not None and not _has_summarizable_content(moments)
    ):
        return _empty_record_summary(period)

    top_mood = dominant_emotion_by_count(mood_counts) or "calm"
    top_label = EMOTION_LABELS.get(top_mood, "平静")
    top_cats = sorted(category_breakdown.items(), key=lambda x: -x[1])
    cat_part = ""
    if top_cats:
        labels = [
            CATEGORY_LABELS.get(c[0], c[0]) for c in top_cats[:2]
        ]
        cat_part = f"，{'和'.join(labels)}相关记录较多"

    legacy = _legacy_counts_from_emotion_counts(mood_counts)
    negative = legacy.get("sad", 0) + legacy.get("angry", 0)
    neg_ratio = negative / total if total else 0.0
    if neg_ratio >= 0.4:
        tone = "情绪有些起伏，但你愿意把这些变化记录下来，已经是在照顾自己"
    elif neg_ratio >= 0.2:
        tone = "整体有起有落，能看见自己的节奏很不容易"
    else:
        tone = f"以{top_label}为主，整体比较平稳，这份持续记录很值得肯定"

    if category_filter:
        cat_label = CATEGORY_LABELS.get(category_filter, category_filter)
        text = (
            f"{period_label}在「{cat_label}」下共{total}条心情"
            f"{cat_part}，{tone}～"
        )
    else:
        text = f"{period_label}共{total}条心情{cat_part}，{tone}～"

    long = _is_long_period(period)
    content_part = _content_snippets_for_rule(
        moments or [],
        limit=8 if long else 2,
        snippet_len=48 if long else 18,
    )
    if long and content_part:
        text = (
            f"{period_label}我跟着你的日记走了一遍。"
            f"我看见{content_part}。"
            f"这些事连在一起，就是你这段日子真正在过的生活～"
        )
    elif content_part:
        text = f"{text[:-1]}，也看见了{content_part}～"
    return _clean_summary(
        text,
        hard_cap=LONG_SUMMARY_HARD_CAP if long else MAX_SUMMARY_HARD_CAP,
    )


class MoodPeriodSummaryService:
    async def build_summary(
        self,
        moments: list[DailyMoment],
        *,
        period: str = "today",
        category_filter: str | None = None,
        today: date | None = None,
        companion_name: str = "小星仔",
        attempt: int = 1,
    ) -> dict[str, Any]:
        today = today or date.today()
        scoped = _filter_moments(
            moments,
            period=period,
            today=today,
            category_filter=category_filter,
        )
        total = len(scoped)
        mood_counts, category_breakdown = _aggregate(scoped)
        if not _has_summarizable_content(scoped):
            return {
                "period": period,
                "category_filter": category_filter,
                "summary": _empty_record_summary(period),
                "ai_generated": False,
                "can_retry": False,
                "total_moments": total,
                "mood_counts": mood_counts,
                "dominant_mood": dominant_emotion_by_count(mood_counts),
            }

        stats_line = _stats_line(
            period=period,
            total=total,
            mood_counts=mood_counts,
            category_breakdown=category_breakdown,
            category_filter=category_filter,
        )
        content_block = _content_block(scoped, period=period)
        fallback = _rule_summary(
            period=period,
            total=total,
            mood_counts=mood_counts,
            category_breakdown=category_breakdown,
            category_filter=category_filter,
            moments=scoped,
        )

        ai_summary, ai_generated, can_retry = await self._try_ai(
            stats_line,
            content_block,
            fallback,
            companion_name=companion_name,
            attempt=attempt,
            period=period,
        )
        return {
            "period": period,
            "category_filter": category_filter,
            "summary": ai_summary,
            "ai_generated": ai_generated,
            "can_retry": can_retry,
            "total_moments": total,
            "mood_counts": mood_counts,
            "dominant_mood": dominant_emotion_by_count(mood_counts),
        }

    async def _try_ai(
        self,
        stats_line: str,
        content_block: str,
        fallback: str,
        *,
        companion_name: str = "小星仔",
        attempt: int = 1,
        period: str = "today",
    ) -> tuple[str, bool, bool]:
        if not settings.QWEN_API_KEY:
            return fallback, False, False
        long = _is_long_period(period)
        # 成长轨迹的本周需要思考；今天、本月、本年直接出正文。
        thinking = period == "week"
        if period == "year":
            template = PERIOD_SUMMARY_PROMPT_YEAR
        elif period == "month":
            template = PERIOD_SUMMARY_PROMPT_MONTH
        else:
            template = PERIOD_SUMMARY_PROMPT
        prompt = template.format(
            companion_name=companion_name,
            voice=_companion_voice(companion_name),
            stats_line=stats_line,
            content_block=content_block,
        )
        try:
            provider = QwenLLMProvider()
            raw = await asyncio.wait_for(
                provider.generate(
                    prompt,
                    model=settings.QWEN_FAST_MODEL,
                    max_tokens=1400 if long else (1024 if thinking else 480),
                    temperature=0.6,
                    enable_thinking=thinking,
                ),
                timeout=LONG_AI_CALL_TIMEOUT_SEC if long else AI_CALL_TIMEOUT_SEC,
            )
        except (asyncio.TimeoutError, TimeoutError):
            logger.warning(
                "mood period summary AI timed out after {}s",
                AI_CALL_TIMEOUT_SEC,
            )
            return fallback, False, attempt < 2
        except Exception as exc:
            logger.warning("mood period summary AI failed: {}", exc)
            return fallback, False, False

        usable = _usable_summary(
            raw,
            hard_cap=LONG_SUMMARY_HARD_CAP if long else MAX_SUMMARY_HARD_CAP,
        )
        if usable:
            return usable, True, False
        logger.warning(
            "mood period summary AI: incomplete output (len={}, tail={!r}), using fallback",
            len((raw or "").strip()),
            (raw or "")[-8:],
        )
        return fallback, False, False
