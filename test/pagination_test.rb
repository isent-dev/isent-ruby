# frozen_string_literal: true

require "test_helper"

class PaginationTest < IsentTest::Case
  def page(ids, has_more)
    { object: "list", has_more: has_more, data: ids.map { |id| { object: "email", id: id } } }
  end

  def test_iterate_walks_every_page_with_the_last_id_as_after
    stub_request(:get, "#{IsentTest::BASE}/emails?limit=2").to_return(json(200, page(%w[em_1 em_2], true)))
    stub_request(:get, "#{IsentTest::BASE}/emails?limit=2&after=em_2").to_return(json(200, page(%w[em_3 em_4], true)))
    stub_request(:get, "#{IsentTest::BASE}/emails?limit=2&after=em_4").to_return(json(200, page(%w[em_5], false)))
    emails = client.emails.iterate(limit: 2)

    assert_kind_of Enumerator::Lazy, emails
    assert_equal %w[em_1 em_2 em_3 em_4 em_5], emails.map(&:id).to_a
    assert_kind_of Isent::Models::Email, emails.first
  end

  def test_iterate_is_lazy_and_fetches_only_what_is_used
    first = stub_request(:get, "#{IsentTest::BASE}/contacts?search=a").to_return(json(200, page(%w[c1 c2], true)))
    second = stub_request(:get,
                          "#{IsentTest::BASE}/contacts?search=a&after=c2").to_return(json(200, page(%w[c3], false)))
    contacts = client.contacts.iterate(search: "a")

    assert_not_requested first
    assert_equal %w[c1 c2], contacts.first(2).map(&:id)
    assert_not_requested second
    assert_equal %w[c1 c2 c3], contacts.map(&:id).to_a
    assert_requested second
  end

  def test_iterate_starts_after_the_given_cursor_and_keeps_the_other_parameters
    stub_request(:get, "#{IsentTest::BASE}/suppressions?reason=bounce&after=s0")
      .to_return(json(200, page(%w[s1], true)))
    stub_request(:get, "#{IsentTest::BASE}/suppressions?reason=bounce&after=s1")
      .to_return(json(200, page([], true)))

    assert_equal %w[s1], client.suppressions.iterate(reason: "bounce", after: "s0").map(&:id).to_a
  end

  def test_iterate_with_a_block_yields_each_item
    stub_request(:get, "#{IsentTest::BASE}/webhooks/wh_1/deliveries").to_return(json(200, page(%w[d1 d2], false)))
    seen = []

    assert_nil(client.webhooks.deliveries.iterate("wh_1") { |delivery| seen << delivery.id })
    assert_equal %w[d1 d2], seen
  end

  def test_iterate_raises_the_error_of_a_page
    stub_request(:get, "#{IsentTest::BASE}/broadcasts").to_return(json(200, page(%w[b1], true)))
    stub_request(:get,
                 "#{IsentTest::BASE}/broadcasts?after=b1").to_return(json(401,
                                                                          { name: "invalid_api_key", message: "x" }))
    items = []
    assert_raises(Isent::AuthenticationError) { client.broadcasts.iterate.each { |b| items << b.id } }
    assert_equal %w[b1], items
  end

  def test_a_page_is_enumerable
    stub_request(:get, "#{IsentTest::BASE}/emails").to_return(json(200, page(%w[em_1 em_2], true)))
    list = client.emails.list

    assert_predicate list, :has_more?
    assert_equal "list", list.object
    assert_equal %w[em_1 em_2], list.map(&:id)
    assert_equal 2, list.size
    refute_empty list
    assert_kind_of Enumerator, list.each
    assert_equal({ object: "list", has_more: true, data: %w[em_1 em_2].map { |id| { object: "email", id: id } } },
                 list.to_h)
  end
end
