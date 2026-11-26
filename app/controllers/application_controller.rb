class ApplicationController < ActionController::Base
  include Authentication
  prepend_before_action :redirect_to_onboarding, if: -> { User.none? }

  allow_browser versions: :modern
  stale_when_importmap_changes

  helper_method :onboarding?

  private
    def redirect_to_onboarding = redirect_to(onboarding_path)

    def require_admin
      redirect_to root_path, alert: "Only admins can do that." unless Current.user&.admin?
    end

    # The admin walks through the settings pages once after creating the account.
    def onboarding? = Current.user&.admin? && Setting[:onboarded_at].blank?
end
