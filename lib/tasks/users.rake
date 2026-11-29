# frozen_string_literal: true

namespace :users do
  desc "Grant administrator role to an existing user by email (e.g., bin/rails 'users:grant_admin[potter@example.com]')"
  task :grant_admin, [ :email ] => :environment do |_, args|
    email = args[:email].to_s.strip.downcase
    abort "Usage: bin/rails 'users:grant_admin[email@example.com]'" if email.blank?

    user = User.find_by!(email: email)
    user.update!(role: :admin)
    puts "Granted admin role to #{user.email} (User ##{user.id})."
  end

  desc "Revoke administrator role back to member by email"
  task :revoke_admin, [ :email ] => :environment do |_, args|
    email = args[:email].to_s.strip.downcase
    abort "Usage: bin/rails 'users:revoke_admin[email@example.com]'" if email.blank?

    user = User.find_by!(email: email)
    user.update!(role: :member)
    puts "Revoked admin role from #{user.email} (User ##{user.id})."
  end
end
