# Cyberdeck AI Dataset — Batch 1 of ~10

Date: 2026-12-09 | Built with Claude (AI-generated synthetic content)

## Files
| File | Type | Batch 1 | Target |
|---|---|---:|---:|
| general_knowledge.jsonl | A. Pretraining text | 15 (GK001–015) | 200 |
| uae_knowledge.jsonl | A. Pretraining text | 10 (UK001–010) | 100 |
| technology_knowledge.jsonl | A. Pretraining text | 13 (TK001–013) | 125 |
| uae_emergency.jsonl | C. Emergency reference (for app lookup, NOT training) | 12 (UAE001–012) | 75 |
| instructions.jsonl | B. Instruction fine-tuning | 10 (INST001–010) | (extra) |
| sources.csv | Sources for every entry | 50 rows | 500 |

**Total so far: 50 / 500 (450 left), plus 10 instruction examples.**

## Plan for all 500 entries
- **General Knowledge (200):** Geography 50, Science and nature 50, Space and environment 30, History and civilisations 40, Everyday knowledge and economics 30
- **UAE Knowledge (100):** History and culture 30, Emirates, cities and geography 25, Government services 25, Transport and infrastructure 20
- **UAE Emergency (75):** National numbers 10, Emirate police/ambulance/Civil Defence 15, Procedures (accident, fire, flood, heat, sea) 25, Hospitals and official resources 25
- **Technology (125):** Internet and web 30, Smartphones and software 30, Cybersecurity and privacy 35, AI and emerging tech 30

## Honesty notes (useful for Criterion C)
- **Pretraining text was written by an AI from what it already knows.** Each entry has a reputable source URL so you can check it, but I did **not** check every claim against its source line by line. Spot-check a sample of entries before you train on them.
- **Emergency entries:** the numbers 999, 998, 997, 996 and 995 match the official u.ae emergency numbers page as shown in search results on 2026-12-09. I did not open the full page. Entries marked `NEEDS VERIFICATION` still need checking. The water failure number is 922 on one government page and 992 on other sites.
- Time-sensitive facts to recheck: Dubai Metro lines and fares (UK009), and the FNC's makeup (UK003).

## Batch 1 topics covered
Continents, oceans, deserts, rivers, time zones, water cycle, photosynthesis, states of matter, heart, gravity, Solar System, Moon, climate change, ancient Egypt, printing press | UAE formation, seven emirates, federal government, geography, climate, hospitality, pearl diving, Grand Mosque, Dubai Metro, Emirates ID | Internet, DNS, HTTPS, passwords, 2FA, phishing, updates, phone OSes, hardware, Raspberry Pi, LLMs, local AI, digital footprint | 999/998/997/996/995, utilities, 901, accident and fire procedures, apps, medicine hotline.

## QC checks done
All JSONL lines are valid JSON. All pretraining entries are 80–180 words. No two entries share a topic. IDs are in sequence.
