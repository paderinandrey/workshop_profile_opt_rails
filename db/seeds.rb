# frozen_string_literal: true

# Chewy.strategy(:mastodon) do
#   Dir[Rails.root.join('db', 'seeds', '*.rb')].each do |seed|
#     load seed
#   end
# end
unless Rails.env.test?
  Chewy.strategy(:bypass) do
    Dir[Rails.root.join('db', 'seeds', '*.rb')].each do |seed|
      load seed
    end
  end
end
