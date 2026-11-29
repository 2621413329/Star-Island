import re

from loguru import logger
from openai import APIError, APIConnectionError, APITimeoutError, AuthenticationError, RateLimitError

from app.core.config import settings
from app.exceptions.business import BusinessException
from app.rag.providers import BaseEmbeddingProvider, BaseLLMProvider


def _raise_qwen_error(exc: Exception) -> None:
    if isinstance(exc, AuthenticationError):
        raise BusinessException("千问 API Key 无效或未授权，请检查 QWEN_API_KEY", 502) from exc
    if isinstance(exc, RateLimitError):
        raise BusinessException("千问请求过于频繁，请稍后重试", 429) from exc
    if isinstance(exc, (APIConnectionError, APITimeoutError)):
        raise BusinessException("无法连接千问服务，请检查网络或 QWEN_BASE_URL", 502) from exc
    if isinstance(exc, APIError):
        message = getattr(exc, "message", None) or str(exc)
        raise BusinessException(f"千问接口调用失败: {message}", 502) from exc
    raise BusinessException(f"千问接口调用失败: {exc}", 502) from exc


class QwenLLMProvider(BaseLLMProvider):
    def __init__(self) -> None:
        if not settings.QWEN_API_KEY:
            raise BusinessException("未配置 QWEN_API_KEY，请在 backend/.env 中设置", 500)
        from openai import AsyncOpenAI

        self.client = AsyncOpenAI(api_key=settings.QWEN_API_KEY, base_url=settings.QWEN_BASE_URL)

    async def generate(
        self,
        prompt: str,
        *,
        model: str | None = None,
        enable_thinking: bool = False,
        **kwargs,
    ) -> str:
        chosen = model or settings.QWEN_CHAT_MODEL
        answer = await self._complete(
            prompt,
            model=chosen,
            enable_thinking=enable_thinking,
            **dict(kwargs),
        )
        if answer or not enable_thinking:
            return answer
        # qwen3 开思考时，max_tokens 会先被思考用完，content 为空。
        logger.warning(
            "LLM thinking returned empty content model={} max_tokens={}, retrying without thinking",
            chosen,
            kwargs.get("max_tokens"),
        )
        return await self._complete(
            prompt,
            model=chosen,
            enable_thinking=False,
            **dict(kwargs),
        )

    async def _complete(
        self,
        prompt: str,
        *,
        model: str,
        enable_thinking: bool,
        **kwargs,
    ) -> str:
        extra_body = dict(kwargs.pop("extra_body", None) or {})
        if "11434" in settings.QWEN_BASE_URL:
            extra_body["think"] = enable_thinking
            kwargs.pop("response_format", None)
        else:
            extra_body["enable_thinking"] = enable_thinking
        try:
            response = await self.client.chat.completions.create(
                model=model,
                messages=[{"role": "user", "content": prompt}],
                extra_body=extra_body,
                **kwargs,
            )
        except Exception as exc:
            _raise_qwen_error(exc)
        message = response.choices[0].message
        return _answer_after_thinking(message.content or "")


def _answer_after_thinking(content: str) -> str:
    text = content or ""
    if "</think>" in text:
        text = text.split("</think>")[-1]
    text = re.sub(r"<think>[\s\S]*?</think>", "", text, flags=re.IGNORECASE)
    return text.strip()


class QwenEmbeddingProvider(BaseEmbeddingProvider):
    def __init__(self) -> None:
        if not settings.QWEN_API_KEY:
            raise BusinessException("未配置 QWEN_API_KEY", 500)
        from openai import AsyncOpenAI

        self.client = AsyncOpenAI(api_key=settings.QWEN_API_KEY, base_url=settings.QWEN_BASE_URL)

    async def embed(self, text: str) -> list[float]:
        try:
            response = await self.client.embeddings.create(model=settings.QWEN_EMBEDDING_MODEL, input=text)
        except Exception as exc:
            _raise_qwen_error(exc)
        return response.data[0].embedding
