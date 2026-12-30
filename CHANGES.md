# Changes

## 2026-12-30 v0.0.2

### Breaking
- The minimum version of the `camel` gem dependency is now **0.2**.

### Features
- Added a new `info` subcommand to `/model` for displaying stored model
  metadata, including engine ID, name, URL, capabilities, and context length.
- `/model edit` now supports a `-m` flag that allows selecting any known model
  record from the database, including non-active models such as embedding
  models.
- Added an `-a` flag to `/list` and `/last` commands to display all message
  roles (user, assistant, tool). By default, these commands now filter to show
  only assistant messages.
- `ToolCallProcessor` now tracks and emits `tool_call_id` on tool-role
  messages, allowing consumers to link tool responses to specific calls.

### Fixes
- Replaced regex-based parsing of `n_ctx` and `n_prompt_tokens` from error
  message strings with direct reads of structured attributes in
  `Camel::Errors::ContextSizeExceededError` for more reliable context-overflow
  handling.
- Removed the unsupported Ollama-specific `num_batch` parameter from default
  embedding options to prevent invalid keys in OpenAI `/v1/embeddings` request
  payloads.
- Updated the `context_length` default for the `qwen3-embedding-q8` model from
  `8192` to `32768` to improve retrieval accuracy for token-dense content.
- Reordered `guard_query_length` to execute before tag processing in
  `CollectionSearch`.

### Improvements
- `CollectionSearch` now resolves the embedding model's context window by
  preferring the value seeded from the engine's `n_ctx` into the `models`
  table, falling back to the static `config.yml` value.
- Introduced a `context_margin_ratio` configuration option (default `0.9`) to
  reserve a portion of the context window, accounting for token estimator
  drift.
- Added a retry mechanism in `find_document_records` that shrinks the query
  based on the engine's reported token count when a `ContextSizeExceededError`
  is raised.
- Renamed the `nudge` prompt key to `continue` in `default_config.yml`.
- Updated default configuration values: `document_policy` to `ignoring`,
  `think.strip` to `true`, and `context.format` to `TOON`.
- Added a dedicated `tool` role template (`🪛 %{sender_name}`) and color
  mapping in `MessageFormat`.
- `MessageList#list_conversation` and `MessageList#show_last` now default to
  assistant-only output to reduce noise.

### Build & CI
- Bumped the `camel` gem dependency minimum version to **0.2** in `Rakefile`
  and `camel_chat.gemspec`.
- Added `FASTFETCH` to the environment variable documentation.
- Removed stale `CAMEL_HOST` references from `README.md`.

### Testing
- Added new specs for `MessageFormat` covering role colors, templates, and
  sender display.
- Added specs for the new `/model info` command and `show_model_metadata`
  method.
- Added specs for `choose_editable_model` and updated `edit_model_metadata`
  tests to reflect database-first logic.
- Updated `collection_search_spec.rb` to construct `ContextSizeExceededError`
  with keyword arguments and added tests for the retry logic.
- Added specs for the `-a` flag on `/list` and `/last` commands.
- Updated `tool_call_processor_spec.rb` to include `id:` stubs for tool calls.

### Documentation
- Updated `README.md` to reflect the removal of `CAMEL_HOST` and addition of
  `FASTFETCH`.
- Updated help text for `/model`, `/list`, and `/last` commands to document new
  subcommands and flags.

## 2026-12-28 v0.0.1

### Build & CI
- Bumped the `documentrix` dependency requirement from `>= 1.0.0` to `>= 1.0.1`
  in the `Rakefile` and `camel_chat.gemspec`.

## 2026-01-01 v0.0.0

- Start
