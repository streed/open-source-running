module Admin
  # Manage accounts on a multi-user instance: grant/revoke admin, confirm or
  # unlock, and delete. Every action is authorized by Admin::UserPolicy, which
  # enforces the guardrails (no removing the last admin, no self-delete). The
  # views only render the actions the policy permits; the authorize call is the
  # backstop.
  class UsersController < BaseController
    before_action :set_user, except: :index

    def index
      @users = policy_scope([ :admin, User ])
               .left_joins(:activities)
               .select("users.*, COUNT(activities.id) AS activities_count")
               .group("users.id")
               .order(admin: :desc, created_at: :asc)
    end

    def promote
      authorize [ :admin, @user ]
      @user.update!(admin: true)
      audit!("users.promote", target: @user.id)
      redirect_to admin_users_path, notice: "#{@user.display_name} is now an admin."
    end

    def demote
      authorize [ :admin, @user ]
      @user.update!(admin: false)
      audit!("users.demote", target: @user.id)
      redirect_to admin_users_path, notice: "#{@user.display_name} is no longer an admin."
    end

    def confirm
      authorize [ :admin, @user ]
      @user.confirm
      audit!("users.confirm", target: @user.id)
      redirect_to admin_users_path, notice: "#{@user.display_name}'s email is confirmed."
    end

    def unlock
      authorize [ :admin, @user ]
      @user.unlock_access!
      audit!("users.unlock", target: @user.id)
      redirect_to admin_users_path, notice: "#{@user.display_name}'s account is unlocked."
    end

    def destroy
      authorize [ :admin, @user ]
      @user.destroy
      audit!("users.destroy", target: @user.id)
      redirect_to admin_users_path, notice: "#{@user.display_name}'s account was deleted."
    end

    private

    def set_user
      @user = User.find(params[:id])
    end
  end
end
