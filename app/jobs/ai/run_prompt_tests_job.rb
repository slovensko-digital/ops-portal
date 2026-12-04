# Runs the test cases of an Ai::PromptTestRun, CONCURRENCY at a time, and saves each result as soon as
# it finishes, so the prompt playground shows it while the others still run. A retry runs only the
# cases that have no result yet.
class Ai::RunPromptTestsJob < ApplicationJob
  queue_as :default

  CONCURRENCY = 4

  def perform(run)
    queue = Queue.new
    run.results.unfinished.includes(:test_case).each { queue << it }
    queue.close

    threads = Array.new([ CONCURRENCY, queue.size ].min) do
      Thread.new do
        Rails.application.executor.wrap do
          while (result = queue.pop)
            run_case(run, result)
          end
        end
      end
    end
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.each(&:join) }
  end

  private

  # Gemini and network errors are a result of the case (Ai::PromptTestCase#run). Anything else is a bug:
  # reported, and shown on the case so the page does not wait for it.
  def run_case(run, result)
    result.record!(result.test_case.run(prompt: run.content, model: run.model))
  rescue StandardError => error
    Rollbar.error(error, test_run_id: run.id, test_case_id: result.test_case_id)
    result.update!(error: "Interná chyba: #{error.message}", finished_at: Time.current)
  end
end
