# Background queue length:
# Exercism.redis_tooling_client.llen(Exercism::ToolingJob.key_for_queued_for_background_processing)
module Orchestrator
  class ProcessBackgroundQueue
    include Mandate

    # We keep at most this many background jobs ready for invokers. The rest
    # stay on the website's list.
    MAX_QUEUE_LENGTH = 10

    def call
      $stdout.sync = true
      $stderr.sync = true

      puts "|| Starting background queue processor"

      should_exit = false
      %w[INT TERM].each do |sig|
        trap sig do
          puts "Exit signal recieved"
          should_exit = true
        end
      end

      loop do
        break if should_exit

        sleep(0.1)
        recover_stranded_jobs
        execute
      rescue StandardError => e
        # If stuff goes wrong should we abort the machine
        # or should we just give it a shot. Maybe have a counter?
        puts e
      end
    end

    def execute
      if redis.llen(Exercism::ToolingJob.key_for_queued_for_background_processing).zero?
        sleep(1)
        return
      end

      count = MAX_QUEUE_LENGTH - redis.llen(Queue.instance.ready_background_key)

      # This can be zero or a negative number
      return if count < 1

      puts "|| Moving #{count} jobs from background queue"

      # Queue#promote_from_background makes sure that a crash during a move
      # can't lose the job.
      count.times do
        break unless Queue.instance.promote_from_background
      end
    end

    def recover_stranded_jobs
      RecoverStrandedJobs.()
    rescue StandardError => e
      # A problem here mustn't stop jobs moving off the background queue.
      puts "|| Could not put stranded jobs back on the queue: #{e.message}"
    end

    memoize
    def redis
      Exercism.redis_tooling_client
    end
  end
end
