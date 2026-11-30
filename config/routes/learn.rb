# frozen_string_literal: true

get "/learn", to: "learn#show", as: :learn
post "/learn/benchmarks/:key", to: "learn#import_benchmark", as: :import_learn_benchmark
