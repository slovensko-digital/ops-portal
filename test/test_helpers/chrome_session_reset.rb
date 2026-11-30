require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

module ChromeSessionReset
  def reset!
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => error
    raise unless error.message.include?("* is not a valid URL")

    # Chrome 158 rejects Capybara's wildcard storage reset. Clear the app's
    # origin instead; restarting the browser would add ~1.3 s to every test.
    execute_cdp("Network.clearBrowserCookies")
    execute_cdp("Storage.clearDataForOrigin", origin: Capybara.current_session.server.base_url, storageTypes: "all")
  end
end

# Remove when Capybara ships a fix for https://github.com/teamcapybara/capybara/issues/2865.
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeSessionReset)
