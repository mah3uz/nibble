module Nibble
  # How far a long job has got, said to whoever started it. A quick job says nothing, and nobody listening costs nothing.
  class Progress
    EVERY = 5

    class << self
      def to(out)
        was = current
        self.current = new(out)
        yield
      ensure
        self.current = was
      end

      def step(label, total = nil) = current&.step(label, total)
      def tick = current&.tick

      private

      def current = Thread.current[:nibble_progress]
      def current=(progress)
        Thread.current[:nibble_progress] = progress
      end
    end

    def initialize(out, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @out = out
      @clock = clock
      @said = clock.call
      step(nil)
    end

    def step(label, total = nil)
      @label, @total, @done = label, total, 0
      say if label
    end

    def tick
      @done += 1
      say
    end

    private

    def say
      return if @label.nil? || @clock.call - @said < EVERY

      @said = @clock.call
      count = @total ? "#{@done} of #{@total}" : @done if @done.positive?
      @out.call([ @label, count ].compact.join(": "))
    end
  end
end
