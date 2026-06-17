# frozen_string_literal: true

module Admin
  # Authorization for admin user-management actions. Admin-only throughout, plus
  # guardrails that keep an instance administrable: the last admin can't be
  # demoted or deleted, and an admin can't delete their own account out from
  # under their session.
  class UserPolicy < ApplicationPolicy
    def index? = admin?
    def promote? = admin? && !record.admin?
    def demote? = admin? && record.admin? && other_admin_exists?
    def confirm? = admin? && record.respond_to?(:confirmed?) && !record.confirmed?
    def unlock? = admin? && record.respond_to?(:access_locked?) && record.access_locked?
    def destroy? = admin? && record != user && (!record.admin? || other_admin_exists?)

    class Scope < ApplicationPolicy::Scope
      def resolve = user&.admin? ? scope.all : scope.none
    end

    private

    def admin? = user&.admin?

    # Is there at least one admin other than the record? Gates demote/delete so we
    # never strip the final administrator.
    def other_admin_exists?
      User.where(admin: true).where.not(id: record.id).exists?
    end
  end
end
