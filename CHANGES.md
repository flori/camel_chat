# Changes

## 2027-01-01 v0.0.4

### Features
- Add `Better` token estimator that profiles character composition per 2 KB
  chunk and selects a bytes-per-token divisor based on content type (prose,
  code, JSON, high-entropy)
- Add `seed` parameter to the `generate_image` tool to allow controlling the
  random seed for image generation
- Add `refine` parameter to the `generate_image` tool to enable LLM prompt
  refinement
- Add `CAMEL_CHAT_TOOLS_IMAGE_GENERATOR_PROMPT_KEY` configuration to customize
  the input key for the prompt text in the ComfyUI workflow
- Extract `refined_prompt` from the `PreviewAny` node in the ComfyUI response
  and include it in the `generate_image` result

### Fixes
- Fix `TTS` response format to use `'wav'` instead of `'pcm'` to align with
  `audio.cpp` expectations
- Update default `TTS` and `ASR` service URLs to derive from `CC::CAMEL::URL`
  instead of the retired standalone port
- Fix `generate_image` endpoint URL construction to use `URI` objects and
  correct `/api/` prefixes
- Fix image filename extraction in `generate_image` to use `find` instead of
  `first` to correctly select the image from multiple outputs
- Update browser command existence check in `cc.rb` to handle `open` or
  `xdg-open` availability correctly

### Improvements
- Update `TokenEstimator.estimate` to dispatch `String` input to the new
  `Better` estimator and raw byte counts to `Crude`
- Add `.null` and `#+` methods to `Estimate` for summing per-message results
- Update `Message#token_estimate` to profile content and thinking independently
  and sum the two `Estimate` results
- Update `MessageList` estimate and compaction methods to use per-message
  `inject(Estimate.null)` for more accurate token counting
- Add structured diagnostic data (`n_ctx`, `n_prompt_tokens`, `backtrace`) to
  `ContextSizeExceededError` logs
- Replace hard-coded node-ID lookups in `generate_image` with `_meta.title`
  matching for better workflow compatibility
- Change `refine` default in `generate_image` to `false` (opt-in)

### Testing
- Add `estimate_spec.rb` with coverage for `Estimate` operations and `Better`
  estimator bucket and chunking logic
- Update `message_spec.rb` and `write_file_spec.rb` to reflect content-aware
  token estimation expectations
- Update `generate_image_spec.rb` to mock `poll_for_image` hash return and
  verify workflow injections
- Add spec verifying random seed generation range in `generate_image`
- Update `model_handling_spec.rb` to include endpoint URL in
  `model_with_favourite` expectations
- Update `tts_spec.rb` to expect `'wav'` response format

### Documentation
- Add `### Setting Up generate_image` section in `README.md` covering
  environment variables, workflow export, and node naming contract
- Document `CAMEL_CHAT_TOOLS_IMAGE_GENERATOR_PROMPT_KEY` environment variable
  in `README.md`

## 2026-12-30 v0.0.3

### Features
- Added `-T` flag to `/list` and `/last` commands to display message
  timestamps.
- Displayed live thinking mode state and level details in `/model info` output.
- Implemented logging for model capability fallbacks, including warnings for
  disabled `thinking` or `tools` features and informational messages for
  automatic `context_length` adjustments.

### Improvements
- Refactored model metadata output to use `feedback` instead of `puts` and
  updated separators to use `kramdown_ansi_parse('---')`.
- Replaced `meta.llamaswap.enable_thinking` with
  `capabilities.thinking.supported` for standardized thinking detection; effort
  tiers are now read from `capabilities.effort.<tier>.supported`, falling back
  to `[enabled, disabled]` when absent.
- Updated `model_with_favourite` to display `(id)` when the model ID differs
  from its name and appended `@url` for multi-engine disambiguation.
- Removed the `clean_messages` pre-pass from `list_conversation`; tool messages
  are now rendered as one-liners using `tool_summary_line` from
  `CamelChat::Compaction` in `message_text_for`.
- Removed the `message_type` method and associated icon logic (📨/📸) from
  `display_sender`; role coloring and bolding are now applied directly via
  `role_color`.
- Extracted `build_input_prompt` in `chat.rb` to encapsulate terminal input
  prompt construction.
- Relabeled "Thinking:" to "Thinking Levels:" in `/model info` and printed
  "Thinking: Unavailable" for models lacking thinking capabilities.

### Testing
- Updated `spec/camel_chat/model_handling_spec.rb` to expect `feedback` calls
  instead of `$stdout.puts`.
- Updated `spec/camel_chat/information_spec.rb` to match new thinking state
  output.
- Updated `spec/camel_chat/commands_spec.rb` to include `timestamp: false` in
  mock expectations for `list_conversation` and `show_last`.
- Removed `message_type` test cases and updated `display_sender` assertions in
  `spec/camel_chat/message_format_spec.rb` and
  `spec/camel_chat/message_list_spec.rb` to reflect the removal of icon
  prefixes.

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
