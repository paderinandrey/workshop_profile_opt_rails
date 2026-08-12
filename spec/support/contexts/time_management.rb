# frozen_string_literal: true

shared_context 'with freeze time', freeze_time: true do
  let(:moment) { raise 'Please provide moment of time which will be freezed' }

  around { |spec| Timecop.freeze(moment, &spec) }
end
