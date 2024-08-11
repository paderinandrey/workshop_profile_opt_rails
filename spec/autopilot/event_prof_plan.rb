target = ENV.fetch('TARGET', 'spec/models')
run :event_prof, event: 'factory.create', top_count: 500, paths: target

total_run_time = report.raw_report['absolute_run_time']
total_event_time = report.raw_report['total_time']

threshold = 0.5 * total_run_time

sum = 0.0
sum_event = 0.0

top_groups = report.raw_report['groups'].take_while do |group|
  next false unless sum < threshold

  sum += group['run_time']
  sum_event += group['time']
  true
end

msg = <<~TXT
  Total groups: #{report.raw_report['groups'].size}
  Total times: #{total_event_time} / #{total_run_time}
  Selected groups: #{top_groups.size}
  Selected times: #{sum_event} / #{sum}

  Paths:

TXT

paths = top_groups.map { _1['location'] }

puts msg
puts paths.join("\n")
