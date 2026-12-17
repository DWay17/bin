#!/usr/bin/env -S jq -Mrf
(
  if .resourceType == "Bundle" then
    .entry[]?.resource | select(.resourceType == "Encounter")
  elif .resourceType == "Encounter" then
    .
  else
    empty
  end
)
| {
    # id: .id,
    status: .status,
    # class: (.class.code // .class.display),
    encounterPeriod: .period,
    encounterStart: .period.start,
    encounterEnd: .period.end,
    locations: [
      .location[]? | {
        status: .status,
        # locationRef: .location.reference,
        # locationDisplay: .location.display,
        locationPeriod: .period,
        locationStart: .period.start,
        locationEnd: .period.end
      }
    ]
  }
  