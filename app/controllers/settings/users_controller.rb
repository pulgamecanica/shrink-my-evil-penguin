class Settings::UsersController < AdminController
  before_action :set_user, only: %i[edit update destroy]

  def index
    @users = User.order(:email_address)
  end

  def new
    @user = User.new
  end

  def create
    @user = User.new(user_params)
    if @user.save
      redirect_to settings_users_path, notice: "#{@user.email_address} added."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    attrs = user_params.compact_blank # blank password = keep the current one
    attrs[:admin] = true if @user == Current.user # can't remove your own admin rights
    if @user.update(attrs)
      redirect_to settings_users_path, notice: "#{@user.email_address} updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    return redirect_to(settings_users_path, alert: "You can't delete yourself.") if @user == Current.user

    @user.destroy!
    redirect_to settings_users_path, notice: "#{@user.email_address} removed."
  end

  private
    def set_user = @user = User.find(params[:id])
    def user_params = params.expect(user: %i[email_address password password_confirmation admin])
end
