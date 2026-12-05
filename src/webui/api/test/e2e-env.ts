// The e2e specs assert the enforced-auth path (401 without an identity).
// The shipped default is WEBUI_REQUIRE_AUTH=false, so pin it here for every
// spec; a spec that needs the open default can still override it.
process.env.WEBUI_REQUIRE_AUTH = 'true';
