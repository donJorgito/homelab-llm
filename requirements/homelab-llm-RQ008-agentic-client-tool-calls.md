### homelab-llm.RQ008 - Structured Tool Calls and Context Budget for Agentic Clients

**Description:**

The models configured for the OpenCode-class agentic client (`${OPENCODE_MODEL}` and `${OPENCODE_FAST_MODEL}`) MUST return tool invocations in the structured OpenAI-compatible `tool_calls[]` field, not serialized inside `content`, and MUST be served with a context window large enough to hold the client's system prompt plus tool definitions (~23.6K tokens for OpenCode 1.16). Without the first, the client silently ends each step without applying edits (the failure recorded in ADR-0003). Without the second, the request overflows the context and the client appears to hang (`ContextOverflowError`). Both conditions are what make an agentic client usable on this stack (ADR-0007).

**Parent Requirement:** N/A (personal homelab repository).

**Acceptance Criteria:**

- For each of `${OPENCODE_MODEL}` and `${OPENCODE_FAST_MODEL}`, `POST ${OLLAMA_BASE_URL}/v1/chat/completions` with one declared function and a prompt that requires calling it returns HTTP `200` and a response whose `choices[0].message.tool_calls` array is non-empty.
- The first tool call names the declared function and carries `arguments` that parse as JSON.
- For each of those models, `POST ${OLLAMA_BASE_URL}/api/show` reports `num_ctx` ≥ `32768` in its `parameters`.
- The test is non-destructive: it does not pull, create, delete or modify models.
