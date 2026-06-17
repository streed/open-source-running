class ActivityPolicy < ApplicationPolicy
  def show? = owner?
  def create? = user.present?
  def new? = create?
  def edit? = owner?
  def update? = owner?
  def destroy? = owner?
  def reprocess? = owner?
  def share? = owner?
  def unshare? = owner?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(user: user)
    end
  end

  private

  def owner?
    user.present? && record.user_id == user.id
  end
end
