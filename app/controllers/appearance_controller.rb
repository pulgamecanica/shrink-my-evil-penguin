class AppearanceController < ApplicationController
  def edit
    @appearance = Appearance.for(Current.user)
  end

  def update
    values = Appearance.clean(params.fetch(:appearance, {}).permit(*Appearance::DEFAULTS.keys))
    if params[:reset]
      Current.user.update!(appearance: {})
      notice = "Back to the default look."
    elsif params[:everyone] && Current.user.admin?
      Setting[:appearance_default] = Appearance.default.merge(values)
      Current.user.update!(appearance: {})
      notice = "Saved as everyone's default. People who picked their own look keep it."
    else
      Current.user.update!(appearance: values)
      notice = "Saved. Only you see this look."
    end
    redirect_to edit_appearance_path, notice:
  end
end
