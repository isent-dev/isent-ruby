# frozen_string_literal: true

require "test_helper"

class UtilTest < IsentTest::Case
  def test_uuid_v7_layout_and_time
    ms = 1_764_720_000_123
    uuid = Isent::Util.uuid_v7(ms)

    assert_match(/\A\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}\z/, uuid)
    assert_equal ms, uuid.delete("-")[0, 12].to_i(16)
    assert_operator Isent::Util.uuid_v7, :>, Isent::Util.uuid_v7(ms)
  end

  def test_parse_retry_after
    now = Time.utc(2026, 12, 3, 0, 0, 0)

    assert_in_delta 2.0, Isent::Util.parse_retry_after("2", now)
    assert_in_delta 1.5, Isent::Util.parse_retry_after(" 1.5 ", now)
    assert_in_delta 0.0, Isent::Util.parse_retry_after("0", now)
    assert_in_delta 10.0, Isent::Util.parse_retry_after((now + 10).httpdate, now)
    assert_in_delta 0.0, Isent::Util.parse_retry_after((now - 10).httpdate, now)
    assert_nil Isent::Util.parse_retry_after(nil, now)
    assert_nil Isent::Util.parse_retry_after("", now)
    assert_nil Isent::Util.parse_retry_after("soon", now)
    assert_nil Isent::Util.parse_retry_after("-3", now)
    %w[nan NaN inf Infinity -inf 1e1 +4 0x10].each { |value| assert_nil Isent::Util.parse_retry_after(value, now), value }
  end

  # RFC 9110's three HTTP-date forms, all GMT, read the same whatever the local time zone.
  def test_parse_retry_after_reads_every_http_date_form_as_gmt
    now = Time.utc(2025, 12, 3, 0, 0, 0)
    dates = ["Wed, 03 Dec 2025 00:00:10 GMT", "Wednesday, 03-Dec-25 00:00:10 GMT", "Wed Dec  3 00:00:10 2025"]
    zone = ENV.fetch("TZ", nil)
    %w[UTC America/Los_Angeles Asia/Tokyo].each do |tz|
      ENV["TZ"] = tz

      dates.each { |date| assert_in_delta 10.0, Isent::Util.parse_retry_after(date, now), 0.001, "#{date} in #{tz}" }
    end
  ensure
    ENV["TZ"] = zone
  end

  def test_backoff_is_full_jitter_capped_at_eight_seconds
    max = Object.new.tap { |r| r.define_singleton_method(:rand) { 0.999999 } }

    assert_in_delta 0.5, Isent::Util.backoff(0, max), 0.001
    assert_in_delta 1.0, Isent::Util.backoff(1, max), 0.001
    assert_in_delta 4.0, Isent::Util.backoff(3, max), 0.001
    assert_in_delta 8.0, Isent::Util.backoff(10, max), 0.001
    100.times { assert_operator Isent::Util.backoff(2), :<, 2.0 }
  end

  def test_encode_path
    assert_equal "amira+news@example.com", Isent::Util.encode_path("amira+news@example.com")
    assert_equal "a%2Fb%3Fc%23d%20e", Isent::Util.encode_path("a/b?c#d e")
    assert_equal "%C3%A9", Isent::Util.encode_path("é")
    assert_raises(ArgumentError) { Isent::Util.encode_path(" ") }
    assert_raises(ArgumentError) { Isent::Util.encode_path(nil) }
    assert_equal "...", Isent::Util.encode_path("...")
  end

  def test_dot_segments_are_not_ids
    [".", ".."].each do |id|
      assert_raises(ArgumentError) { Isent::Util.encode_path(id) }
      assert_raises(ArgumentError) { client.domains.get(id) }
      assert_raises(ArgumentError) { client.webhooks.deliveries.replay("wh_1", id) }
    end
    assert_not_requested(:any, /.*/)
  end

  def test_response_rate_limit_tolerates_bad_values
    response = Isent::Response.new(200, { "ratelimit-limit" => "lots" })

    assert_nil response.rate_limit.limit
    refute_predicate response, :idempotent_replayed?
    assert_nil response.request_id
  end
end
