# SpinelTelemetry::Profile: the stack samples taken while a transaction
# ran. It requires nothing.
module SpinelTelemetry
  # A sampled profile, in the protocol's sample format (version 1): the
  # distinct frames, the distinct stacks (lists of frame indexes, the
  # innermost first) and the samples (a stack, a thread, the nanoseconds
  # since the profile started). The program samples; the profile keeps
  # each frame and each stack once.
  #
  # A frame is a line as `Exception#backtrace` or `Thread#backtrace`
  # writes it (`app/models/article.rb:12:in 'Article#title'`), or any
  # other name (`ArticlesController#index`, `SQL SELECT articles`) for a
  # program that samples what it is doing rather than its Ruby stack (a
  # Spinel release build has no backtrace, NOTES.md rule 107). A line
  # that reads as a backtrace frame is sent with its file, line and
  # method, in the application when its file starts with the profile's
  # application root; any other name as a function of the application's.
  # @example
  #   profile = SpinelTelemetry::Profile.new("/srv/app/", "x86_64", "Linux", "6.8.0", "spinel", "2026.12.04")
  #   profile.add_sample(["app/controllers/articles_controller.rb:4:in 'index'"], 0, "1")
  #   profile.add_sample(["SQL SELECT", "ArticlesController#index"], 10_000_000, "1")
  # @api public
  class Profile
    # The protocol needs more samples than this to keep a profile.
    MIN_SAMPLES = 2

    # The prefix of the application's own files (`/srv/app/`); `""` for
    # none.
    # @return [String]
    # @api public
    attr_reader :profile_app_root
    # The machine's architecture (`x86_64`, `arm64`).
    # @return [String]
    # @api public
    attr_reader :profile_architecture
    # The operating system's name (`Linux`).
    # @return [String]
    # @api public
    attr_reader :profile_os_name
    # Its version.
    # @return [String]
    # @api public
    attr_reader :profile_os_version
    # The runtime's name (`spinel`, `ruby`).
    # @return [String]
    # @api public
    attr_reader :profile_runtime_name
    # Its version.
    # @return [String]
    # @api public
    attr_reader :profile_runtime_version
    # The distinct frames, in the order first seen.
    # @return [Array<String>]
    # @api public
    attr_reader :profile_frames
    # The distinct stacks, each its frame indexes joined by commas,
    # innermost first (`"2,0"`).
    # @return [Array<String>]
    # @api public
    attr_reader :profile_stacks
    # Each sample's stack index.
    # @return [Array<Integer>]
    # @api public
    attr_reader :profile_sample_stacks
    # Each sample's thread.
    # @return [Array<String>]
    # @api public
    attr_reader :profile_sample_threads
    # Each sample's time, nanoseconds since the profile started.
    # @return [Array<Integer>]
    # @api public
    attr_reader :profile_sample_times
    # The thread the transaction ran on (`"0"` until set).
    # @return [String]
    # @api public
    attr_accessor :profile_active_thread_id

    # @param app_root [String]
    # @param architecture [String]
    # @param os_name [String]
    # @param os_version [String]
    # @param runtime_name [String]
    # @param runtime_version [String]
    # @api public
    def initialize(app_root, architecture, os_name, os_version, runtime_name, runtime_version)
      @profile_app_root = app_root
      @profile_architecture = architecture
      @profile_os_name = os_name
      @profile_os_version = os_version
      @profile_runtime_name = runtime_name
      @profile_runtime_version = runtime_version
      @profile_frames = Array.new(0) { "" }
      @profile_stacks = Array.new(0) { "" }
      @profile_sample_stacks = Array.new(0) { 0 }
      @profile_sample_threads = Array.new(0) { "" }
      @profile_sample_times = Array.new(0) { 0 }
      @profile_active_thread_id = "0"
      @frame_numbers = { "" => 0 }
      @frame_numbers.delete("")
      @stack_numbers = { "" => 0 }
      @stack_numbers.delete("")
    end

    # Records one sample: the stack innermost first (as a backtrace is
    # written), the nanoseconds since the profile started and the thread.
    # An empty stack is not recorded.
    # @param stack [Array<String>]
    # @param elapsed_ns [Integer]
    # @param thread_id [String]
    # @return [Integer] how many samples it holds
    # @api public
    def add_sample(stack, elapsed_ns, thread_id)
      return @profile_sample_stacks.size if stack.empty?

      key = +""
      i = 0
      while i < stack.size
        key << "," if i > 0
        key << profile_frame_number(stack[i].to_s).to_s
        i += 1
      end
      number = @stack_numbers[key]
      if number.nil?
        number = @profile_stacks.size
        @profile_stacks << key
        @stack_numbers[key] = number
      end
      @profile_sample_stacks << number.to_i
      @profile_sample_threads << thread_id
      @profile_sample_times << elapsed_ns.to_i
      @profile_sample_stacks.size
    end

    # How many samples it holds.
    # @return [Integer]
    # @api public
    def profile_sample_count
      @profile_sample_stacks.size
    end

    # Whether it holds enough samples to be sent (more than
    # {MIN_SAMPLES}); {Client#send_profiled_transaction} leaves out one
    # that does not.
    # @return [Boolean]
    # @api public
    def profile_sendable?
      @profile_sample_stacks.size > MIN_SAMPLES
    end

    private

    def profile_frame_number(line)
      number = @frame_numbers[line]
      return number.to_i unless number.nil?

      made = @profile_frames.size
      @profile_frames << line
      @frame_numbers[line] = made
      made
    end
  end
end
