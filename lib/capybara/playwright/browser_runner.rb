module Capybara
    module Playwright
      # playwright-ruby-client provides 3 methods to launch/connect browser.
      #
      # Playwright.create do |playwright|
      #   playwright.chromium.launch do |browser|
      #
      # Playwright.connect_to_playwright_server do |playwright| ...
      #   playwright.chromium.launch do |browser|
      #
      # Playwright.connect_to_browser_server do |browser| ...
      #
      # This class provides start/stop methods for driver.
      # This is responsible for
      # - managing PlaywrightExecution
      # - launching browser with given option if needed
      class BrowserRunner
        class PlaywrightConnectToPlaywrightServer
          def initialize(endpoint_url, options)
            @ws_endpoint = endpoint_url
            @browser_type = options[:browser_type] || :chromium
            unless %i(chromium firefox webkit).include?(@browser_type)
              raise ArgumentError.new("Unknown browser_type: #{@browser_type}")
            end
            @browser_options = BrowserOptions.new(options)
          end

          def playwright_execution
            ::Playwright.connect_to_playwright_server("#{@ws_endpoint}?browser=#{@browser_type}")
          end

          def playwright_browser(execution)
            browser_type = execution.playwright.send(@browser_type)
            browser_options = @browser_options.value
            browser_type.launch(**browser_options)
          end

          def stop(execution)
            execution.stop
          end
        end

        class PlaywrightConnectToBrowserServer
          def initialize(endpoint_url, options)
            @ws_endpoint = endpoint_url
            @browser_type = options[:browser_type] || :chromium
            unless %i(chromium firefox webkit).include?(@browser_type)
              raise ArgumentError.new("Unknown browser_type: #{@browser_type}")
            end
            @browser_options = BrowserOptions.new(options)
          end

          def playwright_execution
            # requires playwright-ruby-client >= 1.54.1
            ::Playwright.connect_to_browser_server(@ws_endpoint, browser_type: @browser_type.to_s)
          end

          def playwright_browser(execution)
            execution.browser
          end

          def stop(execution)
            execution.stop
          end
        end

        class PlaywrightCreate
          # Seconds to wait before sending each signal to Playwright.
          STOP_SIGNALS = { TERM: 1, KILL: 5 }.freeze

          def initialize(options)
            @playwright_cli_executable_path = options[:playwright_cli_executable_path] || 'npx playwright'
            @browser_type = options[:browser_type] || :chromium
            unless %i(chromium firefox webkit).include?(@browser_type)
              raise ArgumentError.new("Unknown browser_type: #{@browser_type}")
            end
            @browser_options = BrowserOptions.new(options)
          end

          def playwright_execution
            ::Playwright.create(
              playwright_cli_executable_path: @playwright_cli_executable_path,
            )
          end

          def playwright_browser(execution)
            browser_type = execution.playwright.send(@browser_type)
            browser_options = @browser_options.value
            browser_type.launch(**browser_options)
          end

          # Playwright exits when its input pipe closes. A process forked while
          # the browser is open holds a copy of that pipe, so Playwright and
          # execution.stop would otherwise keep waiting until that process ends.
          def stop(execution)
            process = playwright_process(execution)
            stopping = Thread.new { execution.stop }
            STOP_SIGNALS.each do |signal, seconds|
              break if stopping.join(seconds)

              signal_process_group(signal, process)
            end
            stopping.join
          end

          # playwright-ruby-client has no public API for the process it starts.
          private def playwright_process(execution)
            connection = execution.instance_variable_get(:@connection)
            transport = connection.instance_variable_get(:@transport)
            transport.instance_variable_get(:@thread)
          end

          private def signal_process_group(signal, process)
            Process.kill(signal, -process.pid) if process&.alive?
          rescue SystemCallError
            # Playwright has already exited, or the platform has no process groups.
          end
        end

        def initialize(options)
          @runner =
            if options[:playwright_server_endpoint_url]
              PlaywrightConnectToPlaywrightServer.new(options[:playwright_server_endpoint_url], options)
            elsif options[:browser_server_endpoint_url]
              PlaywrightConnectToBrowserServer.new(options[:browser_server_endpoint_url], options)
            else
              PlaywrightCreate.new(options)
            end
        end

        # @return [::Playwright::Browser]
        def start
          @pid = Process.pid unless @playwright_execution
          @playwright_execution ||= @runner.playwright_execution
          @runner.playwright_browser(@playwright_execution)
        end

        # A forked child inherits the parent's connection. Closing the browser
        # or stopping Playwright from the child would break the parent's session.
        def started_in_current_process?
          @pid == Process.pid
        end

        def stop
          @runner.stop(@playwright_execution) if @playwright_execution && started_in_current_process?
        ensure
          @playwright_execution = nil
        end
      end
    end
  end
