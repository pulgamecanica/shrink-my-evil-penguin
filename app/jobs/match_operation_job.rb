class MatchOperationJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(operation)
    result = LibraryMatch.new(operation.files).run
    operation.update!(match_result: result.merge("finished" => Time.current.iso8601))
    Turbo::StreamsChannel.broadcast_refresh_to(operation)
  end
end
