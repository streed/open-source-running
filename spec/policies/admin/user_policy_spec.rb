require "rails_helper"

RSpec.describe Admin::UserPolicy do
  # The first account created is auto-promoted to admin (User#grant_admin_to_first_user),
  # so `admin` is the sole admin unless a second :admin is created.
  let(:admin) { create(:user, :admin) }

  describe "a non-admin actor" do
    before { admin } # the first-created account is auto-promoted, so make it the admin
    let(:actor) { create(:user) }
    let(:target) { create(:user) }

    it "is denied every action" do
      policy = described_class.new(actor, target)
      expect(policy.index?).to be(false)
      expect(policy.promote?).to be(false)
      expect(policy.destroy?).to be(false)
    end
  end

  describe "an admin acting on a regular member" do
    let(:member) { admin && create(:user) }

    subject { described_class.new(admin, member) }

    it { expect(subject.index?).to be(true) }
    it { expect(subject.promote?).to be(true) }
    it { expect(subject.demote?).to be(false) }
    it { expect(subject.destroy?).to be(true) }

    it "can confirm an unconfirmed member" do
      # Email is off in the test env, so new accounts auto-confirm on create
      # (User#auto_confirm_unless_required); clear it to model an unconfirmed user.
      member.update_column(:confirmed_at, nil)
      expect(described_class.new(admin, member).confirm?).to be(true)
    end

    it "can unlock a locked member" do
      member.lock_access!
      expect(described_class.new(admin, member).unlock?).to be(true)
    end
  end

  describe "guardrails around the last admin" do
    it "won't demote or delete the only admin (acting on self)" do
      policy = described_class.new(admin, admin)
      expect(policy.demote?).to be(false)
      expect(policy.destroy?).to be(false)
    end

    it "allows demoting another admin once a second one exists" do
      other = create(:user, :admin)
      expect(described_class.new(admin, other).demote?).to be(true)
      expect(described_class.new(admin, other).destroy?).to be(true)
    end

    it "still forbids an admin from deleting their own account" do
      create(:user, :admin) # a second admin exists
      expect(described_class.new(admin, admin).destroy?).to be(false)
    end
  end
end
