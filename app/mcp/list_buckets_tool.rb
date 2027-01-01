# Lets AI apps see what the owner is saving up in buckets, if the owner has said they may.
class ListBucketsTool < MCP::Tool
  extend BucketTools

  tool_name "list_buckets"
  title "List the buckets"
  description <<~TEXT.squish
    Lists the owner's buckets, which hold money that builds up for something past payday, such as a holiday, with what's in each, how far it is from its goal and what goes in every month.
    It also says what each account has that isn't in one.
    Use it when they ask how much they've saved up for something or whether they can afford it from a bucket, and always before change_buckets.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(type: "object", properties: {}, additionalProperties: false)

  output_schema(**BucketTools::SCHEMA)

  class << self
    def call(server_context:) = explaining_problems { buckets_answer(bucket_app(server_context).user) }
  end
end
