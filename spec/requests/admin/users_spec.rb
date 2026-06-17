require "rails_helper"

RSpec.describe "Admin::Users", type: :request do
  let!(:admin) { create(:user, :admin) }

  context "as an admin" do
    before { sign_in admin }

    it "lists the accounts" do
      create(:user, name: "Casey Member")
      get admin_users_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Casey Member")
    end

    it "renders timestamps in the signed-in user's time zone" do
      admin.update!(time_zone: "America/New_York")
      member = create(:user, name: "Casey Member")
      # 02:30 UTC on Jan 15 is still Jan 14 (21:30) in New York.
      member.update_column(:created_at, Time.utc(2026, 1, 15, 2, 30))

      get admin_users_path

      expect(response.body).to include("January 14, 2026")
      expect(response.body).not_to include("January 15, 2026")
    end

    it "promotes a member to admin" do
      member = create(:user)
      patch promote_admin_user_path(member)
      expect(response).to redirect_to(admin_users_path)
      expect(member.reload).to be_admin
    end

    it "revokes admin from another admin" do
      other = create(:user, :admin)
      patch demote_admin_user_path(other)
      expect(other.reload).not_to be_admin
    end

    it "refuses to demote the last admin" do
      patch demote_admin_user_path(admin)
      expect(response).to redirect_to(root_path)
      expect(admin.reload).to be_admin
    end

    it "deletes a member" do
      member = create(:user)
      expect { delete admin_user_path(member) }.to change(User, :count).by(-1)
    end

    it "refuses to let an admin delete themselves" do
      expect { delete admin_user_path(admin) }.not_to change(User, :count)
      expect(response).to redirect_to(root_path)
    end

    it "confirms an unconfirmed user" do
      member = create(:user)
      # Email is off in the test env, so accounts auto-confirm on create; clear it
      # to genuinely exercise the confirm action.
      member.update_column(:confirmed_at, nil)
      patch confirm_admin_user_path(member)
      expect(member.reload.confirmed?).to be(true)
    end

    it "unlocks a locked user" do
      member = create(:user)
      member.lock_access!
      patch unlock_admin_user_path(member)
      expect(member.reload.access_locked?).to be(false)
    end
  end

  it "blocks non-admins" do
    sign_in create(:user)
    get admin_users_path
    expect(response).to redirect_to(root_path)
  end
end
