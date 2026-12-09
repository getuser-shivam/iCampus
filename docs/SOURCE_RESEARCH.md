# Source and Integration Research

Reviewed 2026-12-09. These are candidates and references, not claims of implemented integrations.

| Source | Appropriate use | Status / constraints |
| --- | --- | --- |
| [RRM notices](https://rrmc.tu.edu.np/notices), [TU FoHSS notices](https://fohss.tu.edu.np/notices), [PSC notices](https://psc.gov.np/category/notice) | Primary sources for campus, faculty and public-service information | Bundled links and dated snapshot exist; live RRM/FoHSS parser requires Functions deployment. Verify source details and deadlines. |
| [TU Philosophy downloads](https://fohss.tu.edu.np/downloads?category=14) | Official syllabus references | Link to official documents; verify curriculum and permission before reproducing text. |
| [Moodle external services](https://moodledev.io/docs/6.0/apis/subsystems/external) | Integrate courses from an authorized institution's Moodle installation | Requires site-specific enabled services and authorized credentials. Moodle's newer REST API is still being expanded; don't assume endpoint parity. |
| [Open edX](https://github.com/openedx/openedx-platform) | Study feature architecture or consider a separate LMS integration | AGPL-3.0; evaluate license obligations before reusing code. Not an iCampus dependency. |
| [YouTube embedded player API](https://developers.google.com/youtube/iframe_api_reference) | Link or embed selected educational videos | Respect attribution and player policies; embeds can fail and should fall back to source links. |
| [Reddit Data API terms](https://redditinc.com/policies/data-api-terms) | Optional permitted community discovery | Requires appropriate access and compliance with usage, retention and rate limits. Community content is not an official source. |
| [GitHub REST API](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api) | Discover public open-source projects and their licenses | Respect rate limits and repository licenses; do not treat public code as unrestricted content. |
| [Groq rate limits](https://console.groq.com/docs/rate-limits) | AI inference | Limits are account/organization specific. Respect response headers and 429s; rates and free availability may change. |

The whole internet is not a finite or reliably accessible data source. Add adapters one at a time after confirming access, robots rules, provider terms, privacy, content rights and operational budget. This document does not authorize scraping protected sites, bypassing authentication or collecting private user content.
