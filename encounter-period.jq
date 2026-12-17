#!/usr/bin/env -S jq -Mrf
.entry[]?.resource
| select(.resourceType == "Encounter")
| {
    # id: .id,
    encounterPeriod: .period,
    locations: [
      .location[]? | {
        # locationRef: .location.reference,
        # locationDisplay: .location.display,
        status: .status,
        locationPeriod: .period
      }
    ]
  }
