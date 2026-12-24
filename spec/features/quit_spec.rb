# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'quitting a Playwright session', type: :feature do
  let(:session) { Capybara::Session.new(:playwright) }

  after { session.quit }

  # Skips at_exit handlers so the child does not run RSpec's own.
  def run_in_forked_child
    pid = fork do
      begin
        yield
        exit!(0)
      rescue Exception => error
        warn "#{error.class}: #{error.message}"
        exit!(1)
      end
    end
    Process.wait2(pid).last
  end

  def with_running_forked_child
    pid = fork { sleep }
    yield
  ensure
    Process.kill(:KILL, pid)
    Process.wait(pid)
  end

  it 'disconnects the browser when Capybara quits the session' do
    session.visit('about:blank')
    browser = session.driver.with_playwright_page { |page| page.context.browser }

    session.quit

    expect(browser).not_to be_connected
  end

  it 'can quit the same driver again at process exit' do
    session.visit('about:blank')
    driver = session.driver
    session.quit

    expect { driver.quit }.not_to raise_error
  end

  it 'starts a fresh browser on the next visit after quitting the driver' do
    session.visit('about:blank')
    session.driver.quit

    session.visit('data:text/html,<title>New browser</title>')

    expect(session.title).to eq('New browser')
  end

  it 'keeps the browser available across a normal session reset' do
    session.visit('about:blank')
    browser = session.driver.with_playwright_page { |page| page.context.browser }

    session.reset!
    session.visit('about:blank')

    expect(session.driver.with_playwright_page { |page| page.context.browser }).to equal(browser)
  end

  it "keeps the parent's browser open when a forked child quits the session" do
    session.visit('about:blank')
    run_in_forked_child { session.quit }

    session.visit('data:text/html,<title>Parent browser</title>')

    expect(session.title).to eq('Parent browser')
  end

  it 'can quit an inherited session in a forked child' do
    session.visit('about:blank')

    expect(run_in_forked_child { session.quit }).to be_success
  end

  it 'starts a new browser in a forked child after quitting the inherited driver' do
    session.visit('about:blank')

    child_status = run_in_forked_child do
      session.driver.quit
      session.visit('data:text/html,<title>Child browser</title>')
      expect(session.title).to eq('Child browser')
      session.quit
    end

    expect(child_status).to be_success
  end

  it 'quits without waiting for a running forked child' do
    session.visit('about:blank')

    with_running_forked_child do
      expect { Timeout.timeout(10) { session.quit } }.not_to raise_error
    end
  end

  it 'quits without waiting for a running forked child when the browser cannot be closed' do
    session.visit('about:blank')
    browser = session.driver.with_playwright_page { |page| page.context.browser }
    allow(browser).to receive(:close).and_raise(Playwright::Error.new(message: 'Unable to close'))

    with_running_forked_child do
      expect { Timeout.timeout(15) { session.quit } }.to raise_error(Playwright::Error, 'Unable to close')
    end
  end
end
