BEGIN {
  FS = "|"
  OFS = "|"
  codes[1] = "USD"
  codes[2] = "EUR"
  codes[3] = "GBP"
  codes[4] = "NGN"
  codes[5] = "JPY"
  while ((getline alias_line < aliases) > 0) {
    split(alias_line, alias_fields, "\t")
    merchant_alias[tolower(alias_fields[1])] = alias_fields[2]
  }
  close(aliases)
}

function unhex(s,    i, hi, lo, out, digits) {
  digits = "0123456789ABCDEF"
  out = ""
  for (i = 1; i < length(s); i += 2) {
    hi = index(digits, substr(s, i, 1)) - 1
    lo = index(digits, substr(s, i + 1, 1)) - 1
    out = out sprintf("%c", hi * 16 + lo)
  }
  return out
}

function quote(s) {
  gsub(/\\/, "\\\\", s)
  gsub(/"/, "\\\"", s)
  gsub(/\r/, "\\r", s)
  gsub(/\n/, "\\n", s)
  gsub(/\t/, "\\t", s)
  return "\"" s "\""
}

function trim(s) {
  sub(/^[[:space:]]+/, "", s)
  sub(/[[:space:]]+$/, "", s)
  return s
}

function clean_merchant(s) {
  s = trim(s)
  sub(/[[:space:]]+[Oo][Nn][[:space:]].*$/, "", s)
  sub(/[[:space:]]+[Ff][Oo][Rr][[:space:]].*$/, "", s)
  sub(/[.,;:]+$/, "", s)
  s = trim(s)
  gsub(/[[:space:]]+/, " ", s)
  return s
}

function normalize_merchant(s,    l) {
  s = clean_merchant(s)
  if (s == "") return ""
  l = tolower(s)
  if (s ~ /^[0-9.:]+$/) return ""
  if (l in merchant_alias) return merchant_alias[l]
  sub(/[[:space:]]+(stores?|branch)[[:space:]]+[0-9]+$/, "", s)
  sub(/[[:space:]]+[0-9]+$/, "", s)
  unknown_merchant++
  return s
}

function amount_in(body,    upper, start, token, code, i, n, p, best, found, scale,
                   parts, fractional, whole) {
  upper = toupper(body)
  best = length(body) + 1
  found = ""
  for (i = 1; i <= 5; i++) {
    code = codes[i]
    if (match(upper, code "[[:space:]]*[0-9][0-9,]*([.][0-9][0-9]?)?") && RSTART < best) {
      best = RSTART
      found = code
      token = substr(body, RSTART, RLENGTH)
    }
  }
  if (match(body, /\$[[:space:]]*[0-9][0-9,]*([.][0-9][0-9]?)?/) && RSTART < best) {
    best = RSTART; found = "USD"; token = substr(body, RSTART, RLENGTH)
  }
  if (match(body, /€[[:space:]]*[0-9][0-9,]*([.][0-9][0-9]?)?/) && RSTART < best) {
    best = RSTART; found = "EUR"; token = substr(body, RSTART, RLENGTH)
  }
  if (match(body, /£[[:space:]]*[0-9][0-9,]*([.][0-9][0-9]?)?/) && RSTART < best) {
    best = RSTART; found = "GBP"; token = substr(body, RSTART, RLENGTH)
  }
  if (match(body, /¥[[:space:]]*[0-9][0-9,]*([.][0-9][0-9]?)?/) && RSTART < best) {
    best = RSTART; found = "JPY"; token = substr(body, RSTART, RLENGTH)
  }
  if (found == "" || !(found in rate)) return 0
  currency = found
  sub(/^[^0-9]*/, "", token)
  sub(/,$/, "", token)
  if (token ~ /,/) {
    if (token ~ /^[0-9]{1,3}(,[0-9]{3})+([.][0-9]{1,2})?$/) {
      gsub(/,/, "", token)
    } else if (token ~ /^[0-9]+,[0-9]{1,2}$/) {
      sub(/,/, ".", token)
    } else {
      return 0
    }
  }
  if (token !~ /^[0-9]+([.][0-9]{1,2})?$/) return 0
  n = split(token, parts, ".")
  if (n > 2) return 0
  whole = parts[1] + 0
  fractional = n == 2 ? parts[2] : ""
  if (currency == "JPY") {
    if (fractional != "" && fractional + 0 != 0) return 0
    minor = whole
    usd_minor = int(minor * (rate[currency] + 0) * 100 + 0.5)
  } else {
    if (length(fractional) > 2) return 0
    while (length(fractional) < 2) fractional = fractional "0"
    minor = whole * 100 + fractional + 0
    usd_minor = int(minor * (rate[currency] + 0) + 0.5)
  }
  return minor > 0
}

function merchant_in(body, direction,    lower, tail, pos) {
  lower = tolower(body)
  if (direction == "CREDIT" && match(lower, /[[:space:]]from[[:space:]]/)) {
    tail = substr(body, RSTART + RLENGTH)
  } else if (match(lower, /[[:space:]]at[[:space:]]/)) {
    tail = substr(body, RSTART + RLENGTH)
  } else if (match(lower, /[[:space:]]to[[:space:]]/)) {
    tail = substr(body, RSTART + RLENGTH)
  } else {
    return ""
  }
  return clean_merchant(tail)
}

$1 == "RATE" {
  rate[$2] = $3
  next
}

$1 == "ALERT" {
  source = $2
  label = unhex($3)
  body = unhex($4)
  timestamp = $5 + 0
  index_in_file = $6 + 0
  seen++
  lower = tolower(body)
  if (lower ~ /otp|one.time|verification code|security code|passcode/) {
    skipped_otp++
    next
  }
  if (lower ~ /failed|declined|reversed/) {
    skipped_failed++
    next
  }
  if (source == "sms" && lower !~ /debited|credited|spent|paid|charged|purchase|withdrawal|refund|authori[sz]ed|card ending/) {
    skipped_nonpayment++
    next
  }
  if (!amount_in(body)) {
    skipped_unparsed++
    next
  }
  direction = lower ~ /credited|refund/ ? "CREDIT" : "DEBIT"
  credit_kind = direction == "CREDIT" ? (lower ~ /refund/ ? "REFUND" : "INCOME") : "NONE"
  raw_merchant = merchant_in(body, direction)
  merchant = normalize_merchant(raw_merchant)
  if (raw_merchant != "" && mapfile != "") mappings[raw_merchant] = merchant
  review = merchant == "" || lower ~ /authori[sz]ed/ ? "NEEDS_REVIEW" : "AUTO"
  if (merchant == "") missing_merchant++
  key = tolower(merchant) SUBSEP currency SUBSEP minor SUBSEP direction
  if (merchant != "" && (key in representative) &&
      timestamp - representative_time[key] >= 0 &&
      timestamp - representative_time[key] <= 120000) {
    transaction_id = representative[key]
    duplicates++
  } else {
    transaction_id = "txn-" source "-" index_in_file
    if (merchant != "") {
      representative[key] = transaction_id
      representative_time[key] = timestamp
    }
    unique_transactions++
  }
  source_type = source == "sms" ? "SMS" : "NOTIFICATION"
  printf "{\"id\":%s,\"transactionId\":%s,\"sourceType\":%s,\"sourceLabel\":%s,", \
    quote("obs-" source "-" index_in_file), quote(transaction_id), quote(source_type), quote(label)
  printf "\"amountMinor\":%.0f,\"currency\":%s,\"usdMinor\":%.0f,\"usdRate\":%s,", \
    minor, quote(currency), usd_minor, quote(rate[currency])
  printf "\"direction\":%s,\"creditKind\":%s,\"merchant\":%s,\"timestampMs\":%.0f,\"timeBasis\":\"RECEIVED\",\"reviewState\":%s}\n", \
    quote(direction), quote(credit_kind), (merchant == "" ? "null" : quote(merchant)), timestamp, quote(review)
  parsed++
  next
}

END {
  if (mapfile != "") {
    for (raw in mappings) print raw "\t" mappings[raw] > mapfile
    close(mapfile)
  }
  print "seen=" seen " parsed=" parsed " unique=" unique_transactions \
    " duplicates=" duplicates " otp=" skipped_otp \
    " nonpayment=" skipped_nonpayment " failed=" skipped_failed \
    " unparsed=" skipped_unparsed " missing_merchant=" missing_merchant \
    " unmapped_merchants=" unknown_merchant > "/dev/stderr"
  if (seen != 136 || seen != parsed + skipped_otp + skipped_nonpayment + skipped_failed + skipped_unparsed) exit 1
  if (strictAliases && unknown_merchant > 0) exit 1
}
