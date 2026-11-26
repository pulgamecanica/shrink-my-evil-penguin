# First run: the setup token unlocks creating the first account, which becomes the admin.
# After that the admin walks through the settings pages (steps in OnboardingHelper) and finishes here.
class OnboardingController < ApplicationController
  skip_before_action :redirect_to_onboarding
  allow_unauthenticated_access only: %i[show create]
  before_action :require_admin, only: :finish
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to onboarding_path, alert: "Try again later." }

  def show
    return redirect_to(root_path) if User.any?

    session[:setup_token] = params[:token] if params[:token].present?
    @token_ok = SetupToken.valid?(session[:setup_token])
    @user = User.new
  end

  def create
    return redirect_to(root_path) if User.any?
    return redirect_to(onboarding_path, alert: "Open the setup link from the container log first.") unless SetupToken.valid?(session[:setup_token])

    @user = User.new(params.expect(user: %i[email_address password password_confirmation]).merge(admin: true))
    if @user.save
      session.delete(:setup_token)
      start_new_session_for @user
      redirect_to settings_integrations_path, notice: "Welcome! A few settings first; every step has defaults."
    else
      @token_ok = true
      render :show, status: :unprocessable_entity
    end
  end

  def finish
    Setting[:onboarded_at] = Time.current.iso8601
    RunHealthChecksJob.perform_later
    redirect_to root_path, notice: "All set."
  end
end
