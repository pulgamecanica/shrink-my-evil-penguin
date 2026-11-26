# Base for admin-only pages, including Mission Control Jobs.
class AdminController < ApplicationController
  before_action :require_admin
end
