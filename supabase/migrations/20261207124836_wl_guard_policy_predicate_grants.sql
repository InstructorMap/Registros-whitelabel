-- The restrictive role policies invoke this non-exposed predicate; it returns false without a signed-in user.
grant execute on function wl_preautorizaciones_private.admin(uuid) to anon,authenticated;
