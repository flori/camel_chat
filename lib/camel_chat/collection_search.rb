# Shared collection search primitives for document retrieval and LLM
# reranking.
#
# Extracted from {CamelChat::Tools::SearchKnowledge} so that the
# `/collection query` command and the trigger mechanism can reuse
# the same search + rerank pipeline without duplicating logic.
module CamelChat::CollectionSearch
  include CamelChat::Utils::Redact
  include Kramdown::ANSI::Width

  # Searches the active document collection for records matching
  # the given query.
  #
  # @param query [String] the search query
  # @param tags [Array<String>, nil] tag filter
  # @param text_size [Integer, nil] max snippet size
  # @param text_count [Integer, nil] max number of snippets
  # @param min_similarity [Float, nil] minimum similarity threshold
  #
  # @return [Array<Documentrix::Utils::TagResult>] matching records
  def find_document_records(
    query,
    tags: nil, text_size: nil, text_count: nil, min_similarity: nil
  )
    effective_query  = guard_query_length(query)
    tags = Documentrix::Utils::Tags.new(
      tags, valid_tag: /\A#*([-\w.\]\[]+)/
    )
    embedding_prompt = config.embedding.model.prompt?
    log(
      :info, 'Embedding search request',
      data: {
        url:        redact_password(embedding_engine.base_url),
        model:      config.embedding.model.to_h,
        collection: collection,
        query:      effective_query,
        prompt:     embedding_prompt,
      }
    )
    begin
      records = @documents.find_where(
        effective_query,
        tags:,
        prompt:         embedding_prompt,
        text_size:,
        text_count:,
        min_similarity:
      )
    rescue Camel::Errors::ContextSizeExceededError => e
      n_ctx = e.n_ctx
      raise e unless n_ctx
      effective_query = truncate_for_retry(effective_query, e)
      records = @documents.find_where(
        effective_query,
        tags:,
        prompt:         embedding_prompt,
        text_size:,
        text_count:,
        min_similarity:
      )
    end
    log(
      :info, 'Embedding search response',
      data: {
        url:          redact_password(embedding_engine.base_url),
        collection:   collection,
        query:        effective_query,
        result_count: records.size,
        top:          records.first&.similarity&.round(4),
      }
    )
    records
  end

  # Truncates the query so its estimated token count fits within the
  # configured margin of the embedding model's context window (default
  # 90 %). The margin absorbs the crude estimator's drift on token-dense
  # content (code, stack traces). Uses proportional scaling — no magic
  # byte ratio.
  #
  # @param query [String] the raw search query
  # @return [String] the query, possibly truncated
  def guard_query_length(query)
    ctx = embedding_context_length
    return query unless ctx
    truncate_to_budget(query, (ctx * context_margin).to_i)
  end

  # Resolves the embedding model's context window. Prefers the value seeded
  # from the engine's `n_ctx` into the `models` table (ground truth that
  # survives restarts and model swaps); falls back to the static `config.yml`
  # value when the record is absent or the field is `nil`.
  #
  # @return [Integer, nil] the context window in tokens, or `nil` if unknown
  def embedding_context_length
    db_ctx = models::Model
      .where(engine_id: config.embedding.model.id).first&.context_length
    db_ctx || config.embedding.model.context_length
  end

  # The fraction of the embedding context window available for the query.
  # Sourced from `config.embedding.model.context_margin_ratio`; a 0.9
  # fallback covers configs predating the key.
  #
  # @return [Float] the context margin ratio (0.0..1.0)
  def context_margin
    config.embedding.model.context_margin_ratio? || 0.9
  end

  # Truncates +query+ so its estimated token count fits within +budget+
  # tokens, scaling the character length proportionally. Logs a warning only
  # when truncation actually happens.
  #
  # @param query [String] the query to truncate
  # @param budget [Integer] the maximum estimated token count allowed
  # @return [String] the query, possibly truncated
  def truncate_to_budget(query, budget)
    es = CamelChat::TokenEstimator.estimate(query)
    return query if es.tokens <= budget
    max_chars = (query.length * budget / es.tokens).to_i
    log(:warn, 'Query exceeds embedding context, truncating',
        data: { query_tokens: es.tokens, budget:, max_chars: })
    query[0, max_chars]
  end

  # Shrinks +query+ so it fits the engine's reported context window after a
  # {Camel::Errors::ContextSizeExceededError}. Scales by the engine's own
  # +n_prompt_tokens+ count rather than re-running the crude estimator, so
  # the retry shrinks by the observed overflow instead of repeating the
  # undercount that caused it. Falls back to +n_ctx+ when the field is
  # absent from the error body.
  #
  # @param query [String] the query that just overflowed
  # @param error [Camel::Errors::ContextSizeExceededError] the raised error
  # @return [String] the query, truncated to the safe budget
  def truncate_for_retry(query, error)
    n_ctx  = error.n_ctx
    tokens = error.n_prompt_tokens
    target = (n_ctx * context_margin).to_i
    scale  = tokens&.positive? ? tokens : n_ctx
    max_chars = (query.length * target / scale).to_i
    log(:warn, 'Reshaping query from engine token count',
        data: { target:, n_ctx:, tokens:, max_chars: })
    query[0, max_chars]
  end

  # Reranks a set of records using the LLM with the `rerank` prompt.
  #
  # @param query [String] the original search query
  # @param records [Array<Documentrix::Utils::TagResult>] candidate records
  # @param prompt_name [String, nil] the prompt template to use for
  #   reranking; defaults to `'rerank'`
  # @return [Array<Documentrix::Utils::TagResult>] filtered records
  def rerank_records(query, records, prompt_name: nil)
    candidates = records.each_with_index.map { |r, i|
      "[#{i}] #{r.tags_set.to_s(link: false)} #{truncate(r.text.squeeze, length: 300)}"
    }.join("\n")

    prompt_name ||= 'default'
    rerank_prompt = prompt(prompt_name, context: 'rerank') or
      raise 'missing prompt %s' % prompt_name.inspect
    rerank_prompt = rerank_prompt.to_s
      .named_placeholders_interpolate({ query:, candidates: })

    begin
      if response = generate(prompt: rerank_prompt, truncate: :trailing).full?
        indices = response.scan(/\d+/).map(&:to_i)
          .select { |i| (0...records.size).include?(i) }
        records = records.values_at(*indices) if indices.any?
      end
    rescue => e
      log(:error, e, data: { context: 'rerank' })
    end
    records
  end

  # Injects relevant snippets from the session's trigger collection
  # into the conversation as a tool message.
  #
  # Reads the first entry of the session's `trigger` hash, performs a
  # vector search in the configured collection, reranks the candidates
  # via the LLM, and appends a `trigger_inject` tool message containing
  # the surviving snippets (text, similarity, tags). The message is
  # grouped with the current user message via `group_uuid`.
  #
  # @param content [String] the parsed user message text used as the
  #   search query
  # @param group_uuid [String, nil] the group UUID for message grouping
  #   (shared with the user message and runtime-info message)
  #
  # @return [self, nil] self if snippets were injected, nil if no
  #   trigger is configured, the trigger or embedding is disabled, the
  #   collection or prompt is missing, or no snippets survived reranking
  def trigger_inject(content, group_uuid:)
    embedding.on? or return
    trigger = session.trigger&.each_pair&.first or return
    collection, config = trigger
    unless config['enabled']
      log(:info, 'Trigger for collection %s disabled.' % collection)
      return
    end
    unless col = database_collection?(collection)
      log(:error, 'Unknown collection named %s' % collection)
      return
    end
    prompt_name = config['prompt_name']
    unless rerank_prompt = prompt(prompt_name, context: 'rerank').full?(:to_s)
      log(
        :error, 'Unknown rerank prompt named %s' % prompt_name,
        data: { config: }
      )
      return
    end
    records = []
    switch_collection(collection) do
      records = find_document_records(content, text_count: config['text_count'])
      records.empty? and return
      pre_rerank = records.size
      records    = rerank_records(content, records, prompt_name:)
      log(
        :info,
        'Trigger: %d/%d passed rerank for %s' % [ records.size, pre_rerank, collection ],
        data: {
          collection:,
          prompt_name:,
          records: records.map { |r|
            {
              text:       r.text,
              similarity: r.similarity&.round(4),
              tags:       r.tags_set.to_s(link: false)
            }
          }
        })
      records.empty? and return
    end
    snippets = records.map { |record|
      {
        text:       record.text,
        similarity: record.similarity.to_f,
        tags:       record.tags_set.to_s(link: false),
      }
    }
    message_content = {
      prompt: prompt('snippets_trigger', context: 'internal').to_s,
      collection: {
        name:        collection,
        description: col.description&.to_s,
      },
      snippets:
    }.to_json
    tool_name       = 'trigger_inject'
    messages << CamelChat::Message.new(
      role:        'tool',
      tool_name:   ,
      sender_name: tool_name,
      content:     message_content,
      group_uuid:
    )
    self
  end
end
