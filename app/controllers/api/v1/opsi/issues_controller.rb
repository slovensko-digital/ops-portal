# Basic facts about a report for Opsi, the team's Slack assistant (slovensko-digital/opsi-bot).
# Private: only a caller with OPSI_API_TOKEN gets in. Returns reports in every state, public or
# not, but nothing that identifies a person: no author, description, address, photos or comments.
class Api::V1::Opsi::IssuesController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :authenticate

  rescue_from ActiveRecord::RecordNotFound do
    render json: { message: "not_found" }, status: :not_found
  end

  def show
    @issue = Issue.includes(:state, :responsible_subject, :municipality, :municipality_district, :category, :subcategory, :subtype).find(params.require(:id))
  end

  private

  def authenticate
    expected = ENV["OPSI_API_TOKEN"].presence
    authenticate_or_request_with_http_token("Opsi") do |token, _|
      expected.present? && ActiveSupport::SecurityUtils.secure_compare(token, expected)
    end
  end
end
