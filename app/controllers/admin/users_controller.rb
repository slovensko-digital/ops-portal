class Admin::UsersController < ApplicationController
  layout "admin"

  def index
    @filter = User::AdminFilter.new(**filter_params)
    @users = @filter.users.page(params[:page]).per(50)
  end

  def show
    @user = User.includes(:responsible_subject, :municipalities, :municipality_districts).find(params[:id])
    @login_state = User::LoginState.new(@user)
  end

  private

  def filter_params
    params.slice(:query, :type, :status, :banned).permit(:query, :type, :status, :banned).to_h.symbolize_keys
  end
end
