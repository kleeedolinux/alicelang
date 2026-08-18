require "option_parser"
require "set"
require "digest/sha256"
require "./alice/shared/*"
require "./alice/frontend/*"
require "./alice/semantic/*"
require "./alice/packages/*"
require "./alice/interop/*"
require "./alice/runtime/*"
require "./alice/mir/*"
require "./alice/ownership/*"
require "./alice/driver/*"

module Alice
  VERSION = "0.1.0"
end

Alice::Driver.run
