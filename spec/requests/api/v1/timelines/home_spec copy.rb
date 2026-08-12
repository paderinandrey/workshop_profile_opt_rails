# frozen_string_literal: true

require 'rails_helper'
# using TestProf::AnyFixture::DSL

describe 'Home' do
  let(:scopes)  { 'read:statuses' }

  let_it_be(:user) { Fabricate(:user) }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes) }

  let_it_be(:bob)          { Fabricate(:account) }
  let_it_be(:tim)          { Fabricate(:account) }
  let_it_be(:ana)          { Fabricate(:account) }

  before_all do
    # debugger
    Sidekiq::Testing.inline! do
      # user = fixture(:request_user)
      user.account.follow!(bob)
      # debugger
      user.account.follow!(ana)
      # debugger
      s1 = PostStatusService.new.call(bob, text: 'New toot from bob.')
      # s1.save!
      # debugger
      s2 = PostStatusService.new.call(tim, text: 'New toot from tim.')
      # debugger
      s3 = PostStatusService.new.call(ana, text: 'New toot from ana.')
      # debugger
    end
  end

  describe 'GET /api/v1/timelines/home' do
    subject do
      get '/api/v1/timelines/home', headers: headers, params: params
    end

    let(:params) { {} }

    it_behaves_like 'forbidden for wrong scope', 'write write:statuses'

    context 'when the timeline is available' do
      let(:home_statuses) { bob.statuses + ana.statuses }



      it 'returns http success' do
        subject
        # debugger
        expect(response).to have_http_status(200)
      end

      it 'returns the statuses of followed users', :sidekiq_inline do
        subject
        # debugger
        expect(body_as_json.pluck(:id)).to match_array(home_statuses.map { |status| status.id.to_s })
      end

      context 'with limit param' do
        let(:params) { { limit: 1 } }

        it 'returns only the requested number of statuses', :sidekiq_inline do
          subject
          # debugger
          expect(body_as_json.size).to eq(params[:limit])
        end

        it 'sets the correct pagination headers', :aggregate_failures, :sidekiq_inline do
          subject
          # debugger
          expect(response)
            .to include_pagination_headers(
              prev: api_v1_timelines_home_url(limit: params[:limit], min_id: ana.statuses.first.id),
              next: api_v1_timelines_home_url(limit: params[:limit], max_id: ana.statuses.first.id)
            )
        end
      end
    end

    context 'when the timeline is regenerating' do
      let(:timeline) { instance_double(HomeFeed, regenerating?: true, get: []) }

      before do
        allow(HomeFeed).to receive(:new).and_return(timeline)
      end

      it 'returns http partial content' do
        subject

        expect(response).to have_http_status(206)
      end
    end

    context 'without an authorization header' do
      let(:headers) { {} }

      it 'returns http unauthorized' do
        subject

        expect(response).to have_http_status(401)
      end
    end

    context 'without a user context' do
      let(:token) { Fabricate(:accessible_access_token, resource_owner_id: nil, scopes: scopes) }

      it 'returns http unprocessable entity', :aggregate_failures do
        subject

        expect(response).to have_http_status(422)
        expect(response.headers['Link']).to be_nil
      end
    end
  end
end
