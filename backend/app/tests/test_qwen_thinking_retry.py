"""思考占满输出额度时，应关掉思考再要一次正文。"""

import pytest

from app.core.config import settings
from app.rag.qwen_provider import QwenLLMProvider


class _Message:
    def __init__(self, content: str):
        self.content = content


class _Choice:
    def __init__(self, content: str):
        self.message = _Message(content)


class _Response:
    def __init__(self, content: str):
        self.choices = [_Choice(content)]


class _Completions:
    def __init__(self):
        self.calls = []

    async def create(self, **kwargs):
        think = (kwargs.get("extra_body") or {}).get("think")
        self.calls.append(think)
        if think:
            return _Response("")
        return _Response("今天你把开心记下来了。")


class _Chat:
    def __init__(self, completions):
        self.completions = completions


class _Client:
    def __init__(self, *args, **kwargs):
        self.chat = _Chat(_Completions())


@pytest.mark.asyncio
async def test_empty_thinking_retries_without_thinking(monkeypatch):
    monkeypatch.setattr(settings, "QWEN_API_KEY", "test-key")
    monkeypatch.setattr(settings, "QWEN_BASE_URL", "http://127.0.0.1:11434/v1")
    monkeypatch.setattr(settings, "QWEN_CHAT_MODEL", "qwen3:8b")
    monkeypatch.setattr("openai.AsyncOpenAI", _Client)

    provider = QwenLLMProvider()
    text = await provider.generate("总结今天", max_tokens=256, enable_thinking=True)

    assert text == "今天你把开心记下来了。"
    assert provider.client.chat.completions.calls == [True, False]


@pytest.mark.asyncio
async def test_thinking_answer_is_not_retried(monkeypatch):
    monkeypatch.setattr(settings, "QWEN_API_KEY", "test-key")
    monkeypatch.setattr(settings, "QWEN_BASE_URL", "http://127.0.0.1:11434/v1")
    monkeypatch.setattr(settings, "QWEN_CHAT_MODEL", "qwen3:8b")

    class _AnswerClient(_Client):
        def __init__(self, *args, **kwargs):
            super().__init__()

            async def create(**create_kwargs):
                self.chat.completions.calls.append(
                    (create_kwargs.get("extra_body") or {}).get("think")
                )
                return _Response("今天整体比较平稳。")

            self.chat.completions.create = create

    monkeypatch.setattr("openai.AsyncOpenAI", _AnswerClient)
    provider = QwenLLMProvider()
    text = await provider.generate("总结今天", max_tokens=256, enable_thinking=True)

    assert text == "今天整体比较平稳。"
    assert provider.client.chat.completions.calls == [True]
