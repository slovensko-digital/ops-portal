# Basic facts about a report for Opsi, the team's Slack assistant (slovensko-digital/opsi-bot).
# Private: only a caller with OPSI_API_TOKEN gets in. Returns reports in every state, public or
# not, without the author, description, address or photos. Its activities (comments, updates)
# come with their state, the author's kind and id (never a name) and the first 100 characters of the text.
class Api::V1::Opsi::IssuesController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :authenticate

  rescue_from ActiveRecord::RecordNotFound do
    render json: { message: "not_found" }, status: :not_found
  end

  def show
    @issue = Issue.includes(:state, :responsible_subject, :municipality, :municipality_district, :category, :subcategory, :subtype).find(params.require(:id))
    @activities = OpsiActivityPresenter.for_issue(@issue)
  end

  private

  def authenticate
    expected = ENV["OPSI_API_TOKEN"].presence
    authenticate_or_request_with_http_token("Opsi") do |token, _|
      expected.present? && ActiveSupport::SecurityUtils.secure_compare(token, expected)
    end
  end
end
