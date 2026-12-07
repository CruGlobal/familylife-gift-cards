# frozen_string_literal: true

require "rails_helper"

RSpec.describe "cru-flags feature flags" do
  # Bundler requires a gem by its own name, and cru-flags loads only through the shim for that name.
  # If the gem stops loading, nothing raises: every Flipper.enabled? just reads off in production.
  it "loads the gem and its Railtie with the app" do
    expect(defined?(CruFlags::Railtie)).to eq("constant")
  end

  # Outside the test env Flipper is read-only (the cru CLI is the only writer). Flipper's own test
  # help gives each spec an in-memory adapter instead, which is what lets a spec turn a flag on.
  it "lets a spec turn a flag on" do
    expect(Flipper.enabled?(:cru_flags_spec_example)).to be(false)

    Flipper.enable(:cru_flags_spec_example)

    expect(Flipper.enabled?(:cru_flags_spec_example)).to be(true)
  end
end
