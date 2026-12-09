require 'test_helper'

module Orchestrator
  class ProcessBackgroundQueueTest < Minitest::Test
    MAX_QUEUE_LENGTH = ProcessBackgroundQueue::MAX_QUEUE_LENGTH

    def test_is_fine_with_nothing_in_background_queue
      cmd = ProcessBackgroundQueue.new
      cmd.expects(:loop).yields
      cmd.()
    end

    def test_moves_up_to_MAX_QUEUE_LENGTH_things_over # rubocop:disable Naming/MethodName
      (MAX_QUEUE_LENGTH + 5).times do
        Exercism::ToolingJob.create!(SecureRandom.uuid, :test_runner, "123", "", :ruby, "two-fer",
                                     run_in_background: true)
      end

      assert_equal 0, redis.llen(ready_background_key)
      assert_equal MAX_QUEUE_LENGTH + 5, redis.llen(Exercism::ToolingJob.key_for_queued_for_background_processing)

      cmd = ProcessBackgroundQueue.new
      cmd.expects(:loop).yields
      cmd.()

      assert_equal MAX_QUEUE_LENGTH, redis.llen(ready_background_key)
      assert_equal 0, redis.llen(Exercism::ToolingJob.key_for_queued)
      assert_equal 5, redis.llen(Exercism::ToolingJob.key_for_queued_for_background_processing)
    end

    def test_tops_up_to_MAX_QUEUE_LENGTH # rubocop:disable Naming/MethodName
      (MAX_QUEUE_LENGTH + 5).times do
        Exercism::ToolingJob.create!(SecureRandom.uuid, :test_runner, "123", "", :ruby, "two-fer",
                                     run_in_background: true)
      end
      (MAX_QUEUE_LENGTH - 4).times { redis.rpush(ready_background_key, SecureRandom.uuid) }

      cmd = ProcessBackgroundQueue.new
      cmd.expects(:loop).yields
      cmd.()

      assert_equal MAX_QUEUE_LENGTH, redis.llen(ready_background_key)
      assert_equal MAX_QUEUE_LENGTH + 1, redis.llen(Exercism::ToolingJob.key_for_queued_for_background_processing)
    end

    def test_student_jobs_leave_room_for_background_jobs
      (MAX_QUEUE_LENGTH + 5).times do
        Exercism::ToolingJob.create!(SecureRandom.uuid, :test_runner, "123", "", :ruby, "two-fer",
                                     run_in_background: true)
      end
      MAX_QUEUE_LENGTH.times do
        Exercism::ToolingJob.create!(SecureRandom.uuid, :test_runner, "123", "", :ruby, "two-fer",
                                     run_in_background: false)
      end

      cmd = ProcessBackgroundQueue.new
      cmd.expects(:loop).yields
      cmd.()

      assert_equal MAX_QUEUE_LENGTH, redis.llen(Exercism::ToolingJob.key_for_queued)
      assert_equal MAX_QUEUE_LENGTH, redis.llen(ready_background_key)
    end

    def test_recovers_a_job_stranded_mid_move
      id = SecureRandom.uuid
      queue = Queue.instance
      redis.rpush(queue.moving_key, id)
      redis.hset(queue.moving_since_key, id, Time.now.to_f - Configuration::PROMOTION_TIMEOUT_SECONDS - 1)

      cmd = ProcessBackgroundQueue.new
      cmd.expects(:loop).yields
      cmd.()

      assert_equal [id], redis.lrange(ready_background_key, 0, -1)
      assert_equal 0, redis.llen(queue.moving_key)
    end

    def ready_background_key = Queue.instance.ready_background_key

    def redis
      Exercism.redis_tooling_client
    end
  end
end
