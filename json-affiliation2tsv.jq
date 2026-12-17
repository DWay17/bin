#!/usr/bin/env -S jq -Mrf
# json jq

["ID", "Active", "Parent Organization", "Participating Organization", "Role", "Endpoint", "Last Updated"],

(
  (.entry[]?.resource // .) as $item
  | ($item.id // "") as $id
  | ($item.active // "") as $active
  | ($item.organization.reference // "" | split("/")[1]) as $parentOrganization
  | ($item.participatingOrganization.reference // "" | split("/")[1]) as $participatingOrganization
  | ($item.code[]? | .coding[]? | select(.system == "http://dsf.dev/fhir/CodeSystem/organization-role").code // "") as $role
  | ($item.endpoint[]? | .reference // "" | split("/")[1]) as $endpoint
  | ($item.meta.lastUpdated // "") as $lastUpdated
  | [$id, $active, $parentOrganization, $participatingOrganization, $role, $endpoint, $lastUpdated]
)

| @tsv
