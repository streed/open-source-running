require "rails_helper"

RSpec.describe Setting do
  describe "#secret_present?" do
    it "is true when the encrypted secret is set" do
      expect(Setting.new(smtp_password: "hunter2").secret_present?(:smtp_password)).to be(true)
    end

    it "is false when the secret is blank" do
      expect(Setting.new.secret_present?(:smtp_password)).to be(false)
    end

    it "is false (not raising) when the stored ciphertext can't be decrypted" do
      setting = Setting.new
      allow(setting).to receive(:resend_api_key).and_raise(ActiveRecord::Encryption::Errors::Decryption)
      expect(setting.secret_present?(:resend_api_key)).to be(false)
    end
  end
end
