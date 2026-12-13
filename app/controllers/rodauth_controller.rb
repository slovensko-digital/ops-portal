class RodauthController < ApplicationController
  # Used by Rodauth for rendering views, CSRF protection, running any
  # registered action callbacks and rescue handlers, instrumentation etc.

  # Controller callbacks and rescue handlers will run around Rodauth endpoints.

  # Loading the account here would retrieve it from the session before the
  # Rodauth route retrieves it by login or key, and Rodauth raises when one
  # route retrieves the account twice in different ways (e.g. a logged-in user
  # posting to /login or confirming an email change). Views still load it lazily.
  skip_before_action :current_user
  skip_before_action :check_banned_user
  # before_action :verify_captcha, only: :login, if: -> { request.post? }
  # rescue_from("SomeError") { |exception| ... }

  # Layout can be changed for all Rodauth pages or only certain pages.
  # layout "authentication"
  # layout -> do
  #   case rodauth.current_route
  #   when :login, :create_account, :verify_account, :verify_account_resend,
  #        :reset_password, :reset_password_request
  #     "authentication"
  #   else
  #     "application"
  #   end
  # end
end
