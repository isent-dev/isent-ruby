# frozen_string_literal: true

# The live smoke test: sends one email with an is_test_ key and reads it back, with this SDK.
#
#   export ISENT_API_KEY=is_test_... ISENT_SMOKE_FROM="Smoke <smoke@your-verified-domain>"
#   ruby -Ilib examples/smoke.rb
#
# Sends one email, replays the send with the same Idempotency-Key, then reads the email back. Exits non-zero on any
# failure; skips (exit 0) when ISENT_API_KEY is not set. Only is_test_ keys are accepted. ISENT_BASE_URL points it at
# another API; with ISENT_SMOKE_MOCK=1 (a mock such as Prism, which answers with example data) it checks only that
# every call succeeds.

def fail!(message)
  warn "smoke: FAIL #{message}"
  exit 1
end

SMOKE_QUOTED = '"(?:\\\\.|[^"\\\\])*+"'
SMOKE_ATOM = "[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]++"
SMOKE_LOCAL_WORD = "(?:#{SMOKE_QUOTED}|#{SMOKE_ATOM})".freeze
SMOKE_LOCAL_WORD_RE = /#{SMOKE_LOCAL_WORD}/
SMOKE_LITERAL = '\[(?:\\\\.|[^\[\]\\\\])++\]'
SMOKE_DOMAIN_LABEL = "[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?"
SMOKE_DOMAIN_NAME = "#{SMOKE_DOMAIN_LABEL}(?:[\\x20\\t]*+\\.[\\x20\\t]*+#{SMOKE_DOMAIN_LABEL})*+".freeze
SMOKE_DOMAIN_RE = /\A#{SMOKE_DOMAIN_NAME}\z/
SMOKE_OBS_HOP_RE = /(?:#{SMOKE_LITERAL}|[^,\[])++/
SMOKE_OBS_ROUTE_RE = /\A[\x20\t,]*+@((?:#{SMOKE_QUOTED}|#{SMOKE_LITERAL}|[^":\[])*+):(.*)\z/m
SMOKE_ANGLE = /
  \A[\x20\t]*+(?:#{SMOKE_LOCAL_WORD}(?:#{SMOKE_LOCAL_WORD}|\.|[\x20\t])*+)?
  <((?:#{SMOKE_QUOTED}|#{SMOKE_LITERAL}|[^";<>\[])++)>
  \z
/x
SMOKE_BARE = /\A(?:#{SMOKE_QUOTED}|#{SMOKE_LITERAL}|[^",;<>\[])++\z/
SMOKE_ADDR_SPEC = /
  \A[\x20\t]*+(
    #{SMOKE_LOCAL_WORD}(?:[\x20\t]*+\.[\x20\t]*+#{SMOKE_LOCAL_WORD})*+
  )[\x20\t]*+@[\x20\t]*+(
    [A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:[\x20\t]*+\.[\x20\t]*+[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)*+
    | #{SMOKE_LITERAL}
  )[\x20\t]*+\z
/x

def smoke_unfold_fws(raw)
  return nil if raw.empty? || !raw.ascii_only? || /(?:^|[^\\])(?:\\\\)*\\\r/.match?(raw)

  unfolded = raw.gsub(/\r\n(?=[ \t])/, "")
  /[\x00-\x08\x0a-\x1f\x7f]/.match?(unfolded) ? nil : unfolded
end

SMOKE_NEEDS_DTEXT_ESC = [" ", "\t", "[", "]", "\\"].freeze
SMOKE_WSP = [" ", "\t"].freeze

SMOKE_WSP_BYTES = [32, 9].freeze
SMOKE_ROUTE_WS_BYTES = [32, 9, 44].freeze

def smoke_trim_ascii_ws(str)
  first = 0
  last = str.bytesize
  first += 1 while first < last && SMOKE_WSP_BYTES.include?(str.getbyte(first))
  last -= 1 while last > first && SMOKE_WSP_BYTES.include?(str.getbyte(last - 1))
  str.byteslice(first, last - first)
end

def smoke_trim_leading_route(str)
  idx = 0
  idx += 1 while idx < str.bytesize && SMOKE_ROUTE_WS_BYTES.include?(str.getbyte(idx))
  str.byteslice(idx, str.bytesize - idx)
end

def smoke_strip_comments(raw)
  state = { depth: 0, quotes: false, lit: false, esc: false, out: +"" }
  raw.each_char { |chr| return nil unless smoke_step_char?(state, chr) }
  return if state[:esc] || state[:depth].positive? || state[:quotes] || state[:lit]

  smoke_trim_ascii_ws(state[:out])
end

def smoke_step_char?(state, chr)
  return smoke_step_escaped?(state, chr) if state[:esc]
  return smoke_step_in_comment?(state, chr) if state[:depth].positive?
  return smoke_step_in_quotes?(state, chr) if state[:quotes]
  return smoke_step_in_literal?(state, chr) if state[:lit]

  smoke_step_outside?(state, chr)
end

def smoke_step_escaped?(state, chr)
  state[:out] << chr if state[:depth].zero?
  state[:esc] = false
  true
end

def smoke_step_in_comment?(state, chr)
  return state[:esc] = true if chr == "\\"

  state[:depth] += 1 if chr == "("
  state[:out] << " " if chr == ")" && (state[:depth] -= 1).zero?
  true
end

def smoke_step_in_quotes?(state, chr)
  state[:out] << chr
  state[:esc] = true if chr == "\\"
  state[:quotes] = false if chr == '"'
  true
end

def smoke_step_in_literal?(state, chr)
  return false if chr == "["

  state[:out] << chr
  state[:esc] = true if chr == "\\"
  state[:lit] = false if chr == "]"
  true
end

def smoke_step_outside?(state, chr)
  return false if [")", "]"].include?(chr)
  return (state[:depth] = 1) != 0 if chr == "("

  state[:quotes] = true if chr == '"'
  state[:lit] = true if chr == "["
  state[:out] << chr
  true
end

def smoke_valid_route_hop?(raw_hop)
  hop = smoke_trim_ascii_ws(raw_hop)
  return :empty if hop.empty?
  return false unless hop.start_with?("@")

  dom = smoke_trim_ascii_ws(hop[1..])
  return !smoke_normalize_domain_literal(dom).nil? if dom.start_with?("[") && dom.end_with?("]")

  SMOKE_DOMAIN_RE.match?(dom)
end

def smoke_strip_obs_route(inner)
  return inner unless smoke_trim_leading_route(inner).start_with?("@")

  match = SMOKE_OBS_ROUTE_RE.match(inner)
  return "" unless match

  hops = "@#{match[1]}".scan(SMOKE_OBS_HOP_RE)
  statuses = hops.map { |hop| smoke_valid_route_hop?(hop) }
  statuses.none?(false) && statuses.include?(true) ? match[2] : ""
end

def smoke_addr_spec(cleaned)
  angle = SMOKE_ANGLE.match(cleaned)
  return smoke_strip_obs_route(angle[1]) if angle

  SMOKE_BARE.match?(cleaned) ? cleaned : nil
end

def smoke_normalize_domain_literal(domain)
  state = { esc: false, out: +"" }
  domain[1..-2].each_char { |chr| return nil unless smoke_step_dtext?(state, chr) }
  !state[:esc] && !state[:out].empty? ? "[#{state[:out]}]" : nil
end

def smoke_step_dtext?(state, chr)
  return smoke_step_dtext_esc?(state, chr) if state[:esc]
  return false if ["[", "]"].include?(chr)
  return state[:esc] = true if chr == "\\"
  return true if SMOKE_WSP.include?(chr)
  return false unless (0x21..0x7e).cover?(chr.ord)

  state[:out] << chr
  true
end

def smoke_step_dtext_esc?(state, chr)
  state[:esc] = false
  return false unless smoke_valid_qpair?(chr)

  state[:out] << "\\" if SMOKE_NEEDS_DTEXT_ESC.include?(chr)
  state[:out] << chr
  true
end

def smoke_valid_qpair?(esc)
  esc == "\t" || (0x20..0x7e).cover?(esc.ord)
end

def smoke_normalize_domain(domain)
  domain.start_with?("[") ? smoke_normalize_domain_literal(domain) : domain.delete(" \t")
end

def smoke_normalize_local(raw_local)
  raw_local.scan(SMOKE_LOCAL_WORD_RE).map do |word|
    word.start_with?('"') ? word[1..-2].gsub(/\\(.)/, '\1') : word
  end.join(".")
end

def extract_mailbox(raw)
  unfolded = smoke_unfold_fws(raw.to_s)
  cleaned = unfolded ? smoke_strip_comments(unfolded) : nil
  match = cleaned ? SMOKE_ADDR_SPEC.match(smoke_addr_spec(cleaned).to_s) : nil
  return "" unless match

  local = smoke_normalize_local(match[1])
  domain = smoke_normalize_domain(match[2])
  domain ? "#{local.downcase}@#{domain.downcase}" : ""
end

def expected_recipient?(recipients, to)
  expected_mailbox = extract_mailbox(to)
  return false if expected_mailbox.empty? || !recipients.is_a?(Array) || recipients.empty?

  matched = false
  recipients.each do |address|
    return false unless address.is_a?(String)

    parsed = extract_mailbox(address)
    return false if parsed.empty?

    matched = true if parsed == expected_mailbox
  end
  matched
end

unless ENV["ISENT_SMOKE_LOAD_ONLY"] == "1"
  begin
    require "isent"
    require "time"

    key = ENV.fetch("ISENT_API_KEY", "")
    if key.empty?
      puts "smoke: ISENT_API_KEY is not set; skipping the live smoke test."
      exit 0
    end
    unless key.start_with?("is_test_")
      fail!("ISENT_API_KEY must be an is_test_ key; the smoke test never uses live keys.")
    end
    from = ENV.fetch("ISENT_SMOKE_FROM", "")
    if from.empty?
      fail!("ISENT_SMOKE_FROM is not set: a sender on a verified domain, e.g. Smoke <smoke@mail.example.com>.")
    end
    to = ENV.fetch("ISENT_SMOKE_TO", "")
    to = from if to.empty?
    mock = ENV["ISENT_SMOKE_MOCK"] == "1"

    client = Isent::Client.new(api_key: key)
    stamp = Time.now.utc.iso8601(3)
    subject = "isent SDK smoke #{stamp}"
    params = {
      from: from,
      to: to,
      subject: subject,
      text: "Sent by the isent Ruby SDK smoke test at #{stamp}.",
      tags: [{ name: "source", value: "sdk-smoke" }]
    }
    options = { idempotency_key: "smoke-ruby-#{stamp}" }

    sent = client.emails.send(**params, request_options: options)
    fail!("emails.send returned no id.") if sent.id.to_s.empty?
    puts "smoke: sent email"

    replay = client.emails.send(**params, request_options: options)
    unless mock
      fail!("the replay returned a different email id.") unless replay.id == sent.id
      fail!("the replay did not answer idempotent-replayed: true.") unless replay.last_response.idempotent_replayed?
    end
    puts "smoke: replay returned the same email"

    attempts = 0
    begin
      email = client.emails.get(sent.id)
    rescue Isent::NotFoundError
      attempts += 1
      raise if attempts >= 10

      sleep 1
      retry
    end
    unless mock
      fail!("emails.get returned a different email id.") unless email.id == sent.id
      fail!("emails.get returned a different subject.") unless email.subject == subject
      fail!("emails.get did not include the expected recipient.") unless expected_recipient?(email.to, to)
    end
    puts "smoke: read back email"
    puts "smoke: ok"
  rescue SystemExit
    raise
  rescue Exception # rubocop:disable Lint/RescueException
    fail!("smoke API call failed.")
  end
end
