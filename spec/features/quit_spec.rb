# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'quitting a Playwright session', type: :feature do
  let(:session) { Capybara::Session.new(:playwright) }

  after { session.quit }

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
end
