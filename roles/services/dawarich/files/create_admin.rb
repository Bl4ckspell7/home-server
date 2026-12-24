# Run via `bin/rails runner` on a fresh install: until a user exists, Dawarich
# sends every login, Authentik's too, to /setup. Login matches provider + uid
# first; an email match needs email_verified, which Authentik does not send.
abort "users exist, but none is an Authentik-linked admin" if User.unscoped.exists?

pw = SecureRandom.hex(32)
User.create!(email: ENV.fetch("ADMIN_EMAIL"), password: pw, password_confirmation: pw,
             admin: true, provider: "openid_connect", uid: ENV.fetch("ADMIN_SUB"))
