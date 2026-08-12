# frozen_string_literal: true

ENV['RAILS_ENV'] = 'test'

if ENV['COVERAGE'] == 'true'
  require 'simplecov'

  SimpleCov.start 'rails' do
    if ENV['CI']
      require 'simplecov-lcov'
      formatter SimpleCov::Formatter::LcovFormatter
      formatter.config.report_with_single_file = true
    else
      formatter SimpleCov::Formatter::HTMLFormatter
    end

    enable_coverage :branch

    add_filter 'lib/linter'

    add_group 'Libraries', 'lib'
    add_group 'Policies', 'app/policies'
    add_group 'Presenters', 'app/presenters'
    add_group 'Serializers', 'app/serializers'
    add_group 'Services', 'app/services'
    add_group 'Validators', 'app/validators'
  end
end

# This needs to be defined before Rails is initialized
STREAMING_PORT = ENV.fetch('TEST_STREAMING_PORT', '4020')
ENV['STREAMING_API_BASE_URL'] = "http://localhost:#{STREAMING_PORT}"

require File.expand_path('../config/environment', __dir__)

abort('The Rails environment is running in production mode!') if Rails.env.production?

require 'spec_helper'
require 'rspec/rails'
require 'webmock/rspec'
require 'paperclip/matchers'
require 'capybara/rspec'
require 'chewy/rspec'
require 'email_spec/rspec'

TestProf.configure do |config|
  # путь для сохранения артефактов, например, отчётов ('tmp/test_prof' по умолчанию)
  # config.output_dir = 'tmp/test_prof'

  # использования уникальных имён для артефактов путём добавления временных меток в название
  config.timestamps = true
end

require 'test_prof/recipes/rspec/let_it_be'
TestProf::LetItBe.configure do |config|
  config.default_modifiers[:refind] = true
  config.report_duplicates = :raise
end

TestProf::EventProf.monitor(
  Paperclip::Attachment,
  'paperclip.process', :post_process
)

TestProf::EventProf.monitor(
  Chewy::Index.singleton_class,
  'chewy.import', :import!, :import, :bulk
)

# TestProf::BeforeAll.configure do |config|
#   # config.before(:begin) do
#   #   ActiveRecord::Base.connection.begin_transaction(joinable:  false)
#   #   # что-то выполняется до открытия транзакции
#   # end
#   # # config.after(:begin) do
#   #   ActiveRecord::Base.connection.commit_db_transaction
#   # # end

#   config.after(:rollback) do
#     # что-то выполняется после закрытия транзакции
#     # ActiveRecord::Base.connection.rollback_transaction
#     Redisable.redis.del(Redisable.redis.keys)
#   end
#   # before(:rollback) также доступен
# end

# require 'test_prof/autopilot'

module Paperclip::Testing
  class << self
    def real? = !@fake
    def fake! = @fake = true
    def real! = @fake = false
  end
end

Paperclip::Attachment.prepend(
  Module.new do
    def post_processing = super && Paperclip::Testing.real?
  end
)

Dir[Rails.root.join('spec', 'support', '**', '*.rb')].each { |f| require f }

ActiveRecord::Migration.maintain_test_schema!
WebMock.disable_net_connect!(
  allow_localhost: true,
  allow: Chewy.settings[:host]
)
Sidekiq.logger = nil

DatabaseCleaner.strategy = [:deletion]

Devise::Test::ControllerHelpers.module_eval do
  alias_method :original_sign_in, :sign_in

  def sign_in(resource, _deprecated = nil, scope: nil)
    original_sign_in(resource, scope: scope)

    SessionActivation.deactivate warden.cookies.signed['_session_id']

    warden.cookies.signed['_session_id'] = {
      value: resource.activate_session(warden.request),
      expires: 1.year.from_now,
      httponly: true,
    }
  end
end

RSpec.configure do |config|
  # By default, skip specs that need full JS browser
  config.filter_run_excluding :js

  # By default, skip specs that need elastic search server
  config.filter_run_excluding :search

  # By default, skip specs that need the streaming server
  config.filter_run_excluding :streaming

  config.fixture_paths = [
    Rails.root.join('spec', 'fixtures'),
  ]
  config.use_transactional_fixtures = true
  config.order = 'random'
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!

  # Set type to `cli` for all CLI specs
  config.define_derived_metadata(file_path: Regexp.new('spec/lib/mastodon/cli')) do |metadata|
    metadata[:type] = :cli
  end

  # Set `search` metadata true for all specs in spec/search/
  config.define_derived_metadata(file_path: Regexp.new('spec/search/*')) do |metadata|
    metadata[:search] = true
  end

  config.include Devise::Test::ControllerHelpers, type: :controller
  config.include Devise::Test::ControllerHelpers, type: :helper
  config.include Devise::Test::ControllerHelpers, type: :view
  config.include Devise::Test::IntegrationHelpers, type: :system
  config.include Devise::Test::IntegrationHelpers, type: :request
  config.include ActionMailer::TestHelper
  config.include Paperclip::Shoulda::Matchers
  config.include ActiveSupport::Testing::TimeHelpers
  config.include Chewy::Rspec::Helpers
  config.include Redisable
  config.include ThreadingHelpers
  config.include SignedRequestHelpers, type: :request
  config.include CommandLineHelpers, type: :cli

  config.around(:each, use_transactional_tests: false) do |example|
    debugger
    self.use_transactional_tests = false
    example.run
    self.use_transactional_tests = true
  end

  # config.around(:suite, :transactional) do |suite|
  #   ActiveRecord::Base.connection.begin_transaction(joinable:  false)
  #   binding.pry
  #   suite.run
  #   ActiveRecord::Base.connection.rollback_transaction
  # end

  # config.around(:example) do |context|
  #   if context.metadata[:sidekiq_context]
  #     Sidekiq::Testing.inline! do
  #       context.run
  #     end
  #   end
  # end

  config.before do |ex|
    if ex.metadata[:paperclip]
      Paperclip::Testing.real!
    else
      Paperclip::Testing.fake!
    end
  end

  config.before do |ex|
    if ex.metadata[:sidekiq_inline]
      Sidekiq::Testing.inline!
    else
      Sidekiq::Testing.fake!
    end
  end

  config.before :each, type: :cli do
    stub_reset_connection_pools
  end

  config.before do |example|
    allow(Resolv::DNS).to receive(:open).and_raise('Real DNS queries are disabled, stub Resolv::DNS as needed') unless example.metadata[:type] == :system
  end

  config.after do
    Rails.cache.clear
    # redis.del(redis.keys)
  end

  # Assign types based on dir name for non-inferred types
  config.define_derived_metadata(file_path: %r{/spec/}) do |metadata|
    unless metadata.key?(:type)
      match = metadata[:location].match(%r{/spec/([^/]+)/})
      metadata[:type] = match[1].singularize.to_sym
    end
  end
end

RSpec::Sidekiq.configure do |config|
  config.warn_when_jobs_not_processed_by_sidekiq = false
end

RSpec::Matchers.define_negated_matcher :not_change, :change
RSpec::Matchers.define_negated_matcher :not_eq, :eq
RSpec::Matchers.define_negated_matcher :not_include, :include

def request_fixture(name)
  Rails.root.join('spec', 'fixtures', 'requests', name).read
end

def attachment_fixture(name)
  Rails.root.join('spec', 'fixtures', 'files', name).open
end

def stub_reset_connection_pools
  # TODO: Is there a better way to correctly run specs without stubbing this?
  # (Avoids reset_connection_pools! in test env)
  allow(ActiveRecord::Base).to receive(:establish_connection)
  allow(RedisConfiguration).to receive(:establish_pool)
end

# Account
# Status

TestProf::BeforeAll.configure do |config|
  config.after(:rollback) do
    include Redisable
    redis.del(redis.keys)
  end
end
