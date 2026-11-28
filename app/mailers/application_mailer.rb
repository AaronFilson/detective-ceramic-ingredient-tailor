class ApplicationMailer < ActionMailer::Base
  default from: -> { ENV.fetch("MAILER_FROM", "DCI Tailor <no-reply@glazecalcapp.com>") }
  layout "mailer"
end
