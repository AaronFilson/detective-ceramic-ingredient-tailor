# frozen_string_literal: true

module Admin
  class BaseController < ApplicationController
    before_action :require_authentication
    before_action :require_admin!

    private

    def require_admin!
      return if current_user&.admin?

      respond_to do |format|
        format.html do
          render plain: "403 Forbidden — Administrator role required.", status: :forbidden
        end
        format.any { head :forbidden }
      end
    end
  end
end
