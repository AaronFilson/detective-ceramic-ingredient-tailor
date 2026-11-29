# frozen_string_literal: true

resource :session, only: %i[new create destroy]
resource :registration, only: %i[new create]
resource :account, only: %i[show update destroy] do
  delete :other_sessions, action: :revoke_other_sessions, as: :other_sessions
end
resources :passwords, param: :token, only: %i[new create edit update]
resources :api_tokens, only: %i[create destroy]
