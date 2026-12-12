-- ─────────────────────────────────────────────────────────────────
-- Seed data — run AFTER schema.sql.
-- 5 Dubai dinner spots + one demo plan (fixed uuid) that deals 3 of
-- them, so the vote screen has a link to test against immediately.
-- Safe to re-run: it clears the four tables first.
-- ─────────────────────────────────────────────────────────────────

delete from rsvps;
delete from votes;
delete from plan_spots;
delete from plans;
delete from spots;

insert into spots (id, name, area, cuisine, price_band, min_spend, open_till, vibe, booking_url) values
  ('a0000000-0000-0000-0000-000000000001', 'Reif Japanese Kushiyaki', 'Dubai Hills', 'Japanese',  '$$$', 250, '12am',   'Smoky skewers, tight room, always buzzing', 'https://www.reifother.com'),
  ('a0000000-0000-0000-0000-000000000002', 'Ravi Restaurant',         'Al Satwa',    'Pakistani', '$',    45, '3am',    'Legendary cheap eats, plastic chairs, no bookings', null),
  ('a0000000-0000-0000-0000-000000000003', '3Fils',                   'Jumeirah',    'Seafood',   '$$',  180, '11pm',   'Marina-side, no-reservations, quietly excellent', null),
  ('a0000000-0000-0000-0000-000000000004', 'Bu Qtair',                'Umm Suqeim',  'Seafood',   '$',    60, '11:30pm','Fry-shack on the beach, catch of the day', null),
  ('a0000000-0000-0000-0000-000000000005', 'Tresind Studio',          'DIFC',        'Indian',    '$$$', 550, '11pm',   'Theatrical tasting menu, book weeks ahead', 'https://www.tresindstudio.com');

-- More categories for the hangout-type picker (curated v1 set).
insert into spots (id, name, category, area, cuisine, price_band, min_spend, open_till, vibe, booking_url) values
  ('c0000000-0000-0000-0000-000000000001', 'Tom & Serg',      'cafe', 'Al Quoz',            'Coffee & brunch',   '$$',  90, '6pm',   'Warehouse brunch OG, always a wait for a reason', null),
  ('c0000000-0000-0000-0000-000000000002', '%Arabica JBR',    'cafe', 'JBR',                'Specialty coffee',  '$',   35, '11pm',  'Minimalist, serious beans, sea breeze', null),
  ('c0000000-0000-0000-0000-000000000003', 'Common Grounds',  'cafe', 'JLT',                'Coffee & cake',     '$$',  70, '11pm',  'Cozy booths, enormous cakes, reliable', null),
  ('c0000000-0000-0000-0000-000000000004', 'One Life Kitchen','cafe', 'Design District',    'Coffee & healthy',  '$$',  80, '8pm',   'Plants everywhere, calm, laptop-friendly', null),
  ('d0000000-0000-0000-0000-000000000001', 'QDs',             'shisha', 'Dubai Creek',      'Shisha & grills',   '$$', 150, '1:30am','Creekside cushions, breezy, a classic', null),
  ('d0000000-0000-0000-0000-000000000002', 'SoBe',            'shisha', 'Palm Jumeirah',    'Rooftop shisha',    '$$$',250, '2am',   'Ibiza-style rooftop, sunset crowd', null),
  ('d0000000-0000-0000-0000-000000000003', 'Shimmers',        'shisha', 'Jumeirah Beach',   'Beach shisha',      '$$', 180, '1am',   'Toes in the sand, Gulf right there', null),
  ('d0000000-0000-0000-0000-000000000004', 'Iris',            'shisha', 'The Oberoi',       'Lounge & shisha',   '$$$',220, '2am',   'Dressy rooftop lounge, DJ nights', null),
  ('e0000000-0000-0000-0000-000000000001', 'Cinema Akil',     'movie', 'Al Serkal Avenue',  'Arthouse cinema',   '$',   45, '12am',  'Indie & classics, the Gulf''s only arthouse', null),
  ('e0000000-0000-0000-0000-000000000002', 'Roxy Cinemas',    'movie', 'City Walk',         'Luxury cinema',     '$$',  90, '1am',   'Recliners, blankets, full menu to your seat', null),
  ('e0000000-0000-0000-0000-000000000003', 'Reel Cinemas',    'movie', 'Dubai Mall',        'Blockbuster cinema','$$',  75, '1am',   'Biggest screens in the city, dine-in', null),
  ('e0000000-0000-0000-0000-000000000004', 'VOX Cinemas',     'movie', 'Mall of the Emirates','Cinema',          '$',   55, '1am',   'Reliable multiplex, IMAX & 4DX', null),
  ('f0000000-0000-0000-0000-000000000001', 'Hub Zero',        'games', 'City Walk',         'Arcade & VR',       '$$', 120, '11pm',  'Gaming park, VR, ropes course', null),
  ('f0000000-0000-0000-0000-000000000002', 'Bounce',          'games', 'Al Quoz',           'Trampoline park',   '$$',  95, '10pm',  'Freejumping, dodgeball, wall runs', null),
  ('f0000000-0000-0000-0000-000000000003', 'Dubai Bowling Centre','games','Al Quoz',        'Bowling',           '$',   60, '12am',  'Old-school lanes, zero fuss', null),
  ('f0000000-0000-0000-0000-000000000004', 'The Smash Room',  'games', 'Al Quoz',           'Rage room',         '$$', 130, '9pm',   'Smash plates & electronics, stress gone', null),
  ('10000000-0000-0000-0000-000000000001', 'Reform Social & Grill','brunch','The Lakes',  'Garden brunch',      '$$', 250, '4pm',   'Relaxed garden brunch, dog-friendly lawn', null),
  ('10000000-0000-0000-0000-000000000002', 'Brasserie 2.0',     'brunch', 'Le Royal Meridien','French brunch',  '$$$',350, '4pm',   'Chic French, live cooking stations', null),
  ('10000000-0000-0000-0000-000000000003', 'Ninive',            'brunch', 'Emirates Towers','Levantine brunch', '$$', 295, '4pm',   'Bedouin-tent setting, mezze galore', null),
  ('10000000-0000-0000-0000-000000000004', 'Saffron',           'brunch', 'Atlantis',     'Mega brunch',        '$$$',450, '4pm',   'Legendary over-the-top feast', null),
  ('20000000-0000-0000-0000-000000000001', 'Brix Dessert Bar',  'dessert','Al Wasl',      'Dessert bar',        '$$',  70, '12am',  'Plated desserts, chocolate everything', null),
  ('20000000-0000-0000-0000-000000000002', 'Scoopi Cafe',       'dessert','Al Wasl',      'Ice cream',          '$$',  55, '11pm',  'Wild gelato, gold-leaf sundaes', null),
  ('20000000-0000-0000-0000-000000000003', 'Black Tap',         'dessert','Jumeirah',     'Shakes & sweets',    '$$',  80, '12am',  'CrazyShakes tower over the table', null),
  ('20000000-0000-0000-0000-000000000004', 'Cocoa Room',        'dessert','JLT',          'Cakes & coffee',     '$$',  65, '12am',  'Giant cakes, comfy corners', null),
  ('30000000-0000-0000-0000-000000000001', 'CÉ LA VI',          'vibes',  'Address Sky View','Rooftop lounge',  '$$$',300, '2am',   '54th-floor skyline, sleek crowd', null),
  ('30000000-0000-0000-0000-000000000002', 'Terra Solis',       'vibes',  'Dubai Desert', 'Desert lounge',      '$$', 180, '1am',   'Tomorrowland desert escape, fire pits', null),
  ('30000000-0000-0000-0000-000000000003', 'Koko Bay',          'vibes',  'Palm Jumeirah','Beach lounge',       '$$$',250, '2am',   'Bali vibes, sunset cocktails', null),
  ('30000000-0000-0000-0000-000000000004', 'The Nine',          'vibes',  'Address Dubai Mall','Gastropub',     '$$', 160, '2am',   'Dark-wood cosy, live music', null),
  ('40000000-0000-0000-0000-000000000001', 'Kite Beach',        'beach',  'Umm Suqeim',   'Public beach',       '$',   30, '10pm',  'Skate, volleyball, food trucks, sunset', null),
  ('40000000-0000-0000-0000-000000000002', 'La Mer',            'beach',  'Jumeirah',     'Beachfront strip',   '$$',  90, '12am',  'Beach + cafes + street art', null),
  ('40000000-0000-0000-0000-000000000003', 'Cove Beach',        'beach',  'Caesars Palace','Beach club',        '$$$',350, '1am',   'Chic loungers, DJ, pool & sea', null),
  ('40000000-0000-0000-0000-000000000004', 'Nikki Beach',       'beach',  'Pearl Jumeirah','Beach club',        '$$$',400, '1am',   'Day-party energy by the water', null),
  ('50000000-0000-0000-0000-000000000001', 'Al Qudra Lakes',    'outdoors','Seih Al Salam','Desert lakes',      '$',   20, '10pm',  'Cycle, picnic, flamingos at dawn', null),
  ('50000000-0000-0000-0000-000000000002', 'Hatta Wadi Hub',    'outdoors','Hatta',       'Mountain activities','$$', 150, '6pm',   'Kayaking, hikes, mountain air', null),
  ('50000000-0000-0000-0000-000000000003', 'Dubai Marina Walk', 'outdoors','Dubai Marina','Waterfront walk',    '$',   40, '12am',  'Yacht-lined stroll, endless cafes', null),
  ('50000000-0000-0000-0000-000000000004', 'The Green Planet',  'outdoors','City Walk',   'Indoor rainforest',  '$$', 130, '6pm',   'Bio-dome jungle, sloths & birds', null),
  ('60000000-0000-0000-0000-000000000001', 'The Huddle Sports Bar','sports','Al Barsha',  'Sports bar',         '$$',  90, '2am',   'Every match on, wings & pitchers', null),
  ('60000000-0000-0000-0000-000000000002', 'Garage Dubai',      'sports', 'Jumeirah',     'Sports bar',         '$$', 100, '3am',   'Screens everywhere, matchday roar', null),
  ('60000000-0000-0000-0000-000000000003', 'Kickers Indoor Football','sports','Al Quoz',  '5-a-side pitch',     '$$',  60, '12am',  'Book a pitch, settle it on the field', null),
  ('60000000-0000-0000-0000-000000000004', 'InSportz Club',     'sports', 'Al Quoz',      'Indoor courts',      '$$',  55, '11pm',  'Football, cricket, basketball courts', null),
  ('70000000-0000-0000-0000-000000000001', 'Lucky Voice',       'karaoke','Grand Millennium','Karaoke rooms',   '$$', 120, '3am',   'Private booths, cheesy anthems', null),
  ('70000000-0000-0000-0000-000000000002', 'Bla Bla',           'karaoke','JBR',          'Bar & karaoke',      '$$', 150, '3am',   '45 bars, big nights, karaoke corner', null),
  ('70000000-0000-0000-0000-000000000003', 'Hummingbird',       'karaoke','JW Marriott Marquis','Karaoke lounge','$$$',200,'3am',   'Glam lounge, live band backing', null),
  ('70000000-0000-0000-0000-000000000004', 'McGettigan''s',     'karaoke','JLT',          'Pub karaoke',        '$$', 110, '2am',   'Irish pub sing-alongs, lively', null);

-- Demo plan for building/testing the vote screen.
insert into plans (id, title, category, area, deadline, status) values
  ('11111111-1111-1111-1111-111111111111', 'Where are we eating Thursday?', 'dinner', 'Dubai', now() + interval '3 hours', 'open');

-- Deal exactly three of the five into the demo plan.
insert into plan_spots (plan_id, spot_id) values
  ('11111111-1111-1111-1111-111111111111', 'a0000000-0000-0000-0000-000000000001'),
  ('11111111-1111-1111-1111-111111111111', 'a0000000-0000-0000-0000-000000000002'),
  ('11111111-1111-1111-1111-111111111111', 'a0000000-0000-0000-0000-000000000003');

-- The real place ids of the five seed venues (sampleDecision.ts uses these
-- ids) and two self-hosted photos with their credits (migration 079's
-- files in public/venues), so the photo paths run on CI too: without them
-- tests/e2e/signed-out-photos.spec.ts passes vacuously. Values as live.
update spots set google_place_id = case id
    when 'a0000000-0000-0000-0000-000000000001' then 'ChIJN0PuVXJpXz4RTi-IEGAvito'
    when 'a0000000-0000-0000-0000-000000000002' then 'ChIJN81uvipDXz4RH_4cyTocRMI'
    when 'a0000000-0000-0000-0000-000000000003' then 'ChIJc_qkbD5CXz4RjckbjFAB3eM'
    when 'a0000000-0000-0000-0000-000000000004' then 'ChIJlbbiwENqXz4RYs-mK1C-G8o'
    when 'a0000000-0000-0000-0000-000000000005' then 'ChIJcfzwzo0TXz4RyQpaHkMBWsE'
  end
  where id in ('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002',
    'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000005');
update spots set photo_url = '/venues/a0000000-0000-0000-0000-000000000004.webp', photo_source = 'wikimedia',
    photo_attribution = 'Ankur P from Pune, India / Wikimedia Commons / CC BY 2.0'
  where id = 'a0000000-0000-0000-0000-000000000004';
update spots set photo_url = '/venues/d0000000-0000-0000-0000-000000000003.webp', photo_source = 'wikimedia',
    photo_attribution = 'Diego Delso / Wikimedia Commons / CC BY-SA 4.0'
  where id = 'd0000000-0000-0000-0000-000000000003';

-- The landing cover's two spots that the seed lacked (components/landing/
-- heroTiles.ts): DRIFT Beach and Soho Garden, as live holds them -- 008's row,
-- 070's checked facts and 079's Wikimedia photo with its credit, replayed
-- verbatim -- so /credits credits every own photo the front door shows.
insert into spots (id, name, category, area, cuisine, price_band, min_spend, open_till, vibe, booking_url) values
  ('83000000-0000-0000-0000-000000000001', 'DRIFT Beach Dubai', 'beach_club', 'One&Only Royal Mirage', 'Beach club', '$$$', 350, '8pm', 'Quiet luxury, a long pool and a polished beachfront lunch', null),
  ('81000000-0000-0000-0000-000000000001', 'Soho Garden Meydan', 'nightlife', 'Meydan', 'Nightclub', '$$$', 250, '4am', 'Large-scale club nights and international DJ sets', null);
update spots set
  address = 'DRIFT Beach, One&Only Royal Mirage, Al Sufouh, Dubai',
  latitude = 25.095009,
  longitude = 55.150372,
  phone = '+971 4 315 2200',
  website = 'https://www.driftbeachdubai.com/',
  licensed = true,
  reservations = 'recommended',
  good_to_know = 'Sun loungers are first-come, first-served, so book a cabana (from AED 600 for two) for a guaranteed spot. Age: 21+ for pool and beach; 16-20 only with a parent; no under-16s.',
  nearest_station = 'Dubai Media City',
  station_line = 'Dubai Tram',
  station_walk_min = 3,
  facts_checked_on = '2026-09-27',
  facts_sources = '[{"field":"reservations","fact":"Location One&Only Royal Mirage; reservations +971 4 315 2200; pool and beach open 10am-7pm daily","url":"https://www.driftbeachdubai.com/"},{"field":"minimum_age","fact":"Adults-only: pool and beach for 21+; ages 16-20 must be with a parent","url":"https://www.driftbeachdubai.com/"},{"field":"licensed","fact":"French cuisine with a cocktail and wine menu","url":"https://www.driftbeachdubai.com/"},{"field":"spend_pp_aed","fact":"September 2026: sun loungers AED 150 Mon-Thu and AED 200 Fri-Sun, fully redeemable; first-come, first-served","url":"https://www.driftbeachdubai.com/beach-club.html"},{"field":"spend_pp_aed","fact":"No children under 16 in the restaurant or beach club; cabanas from AED 600 for 2 guests","url":"https://www.driftbeachdubai.com/beach-club.html"},{"field":"good_to_know","fact":"Reopened for the new season at One&Only Royal Mirage, Al Safouh","url":"https://whatson.ae/2026/09/11-beach-clubs-in-dubai-reopening-for-the-new-season/"},{"field":"phone","fact":"Royal Mirage coordinates 25.0950093, 55.1503723","url":"https://www.openstreetmap.org/node/5488845421"}]'::jsonb
where id = '83000000-0000-0000-0000-000000000001' and source = 'curated';
update spots set
  address = 'Meydan Racecourse Grandstand, Nad Al Sheba, Dubai',
  latitude = 25.1581391,
  longitude = 55.3001114,
  phone = '+971 56 793 3366',
  website = 'https://sohogardendxb.com/',
  licensed = true,
  nearest_station = 'Business Bay',
  station_line = 'Red Line',
  facts_checked_on = '2026-09-27',
  facts_sources = '[{"field":"good_to_know","fact":"Soho Garden, Racecourse, Meydan Grandstand, Nad Al Sheba, open daily 7pm-4am, closed Sun and Tue; Black for afrobeats/urban, The Code and The Hive for techno","url":"https://whatson.ae/2024/04/these-are-the-best-nightclubs-in-dubai-right-now/"},{"field":"licensed","fact":"Black at Soho Garden serves signature spirits, wine and beer (licensed)","url":"https://whatson.ae/2021/06/black-club-soho-garden/"},{"field":"reservations","fact":"Venues include CODE DXB, Playroom, Black and The Soho Club; WhatsApp booking 971567933366","url":"https://sohogardendxb.com/"},{"field":"address","fact":"Coordinates 25.1581391, 55.3001114","url":"https://www.openstreetmap.org/way/1126015425"}]'::jsonb
where id = '81000000-0000-0000-0000-000000000001' and source = 'curated';
update public.spots set photo_url = '/venues/83000000-0000-0000-0000-000000000001.webp', photo_source = 'wikimedia', photo_attribution = 'Aidas U. / Wikimedia Commons / CC BY 3.0'
  where id = '83000000-0000-0000-0000-000000000001' and source = 'curated' and photo_url is null;
update public.spots set photo_url = '/venues/81000000-0000-0000-0000-000000000001.webp', photo_source = 'wikimedia', photo_attribution = 'Sakena / Wikimedia Commons / CC BY 2.0'
  where id = '81000000-0000-0000-0000-000000000001' and source = 'curated' and photo_url is null;

-- E2E fixture (tests/e2e/deal-sample.spec.ts): the water category, five with
-- a photo and three without. With the 4 seeded beaches the beach family holds
-- exactly nine dealable places, so a deal must be all of them and never a
-- photo-less one. Seeded, not inserted by the spec: the deal pool is cached
-- for an hour, so rows a spec inserts may never reach it.
insert into spots (id, name, category, area, cuisine, price_band, min_spend, open_till, vibe, photo_url) values
  ('e2e00000-0000-0000-0000-000000000001', 'E2E water photo 1', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', '/venues/70000000-0000-0000-0000-000000000001.webp'),
  ('e2e00000-0000-0000-0000-000000000002', 'E2E water photo 2', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', '/venues/70000000-0000-0000-0000-000000000001.webp'),
  ('e2e00000-0000-0000-0000-000000000003', 'E2E water photo 3', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', '/venues/70000000-0000-0000-0000-000000000001.webp'),
  ('e2e00000-0000-0000-0000-000000000004', 'E2E water photo 4', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', '/venues/70000000-0000-0000-0000-000000000001.webp'),
  ('e2e00000-0000-0000-0000-000000000005', 'E2E water photo 5', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', '/venues/70000000-0000-0000-0000-000000000001.webp'),
  ('e2e00000-0000-0000-0000-000000000006', 'E2E water bare 6', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', null),
  ('e2e00000-0000-0000-0000-000000000007', 'E2E water bare 7', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', null),
  ('e2e00000-0000-0000-0000-000000000008', 'E2E water bare 8', 'water', 'JBR', 'Water park', '$$', 0, '', 'E2E fixture spot', null);

-- Test data only (seed.sql never runs on the live project: it deletes every
-- spot). Discover, search and the deal list a curated place only when it can
-- show a real photo (lib/venue-photo.ts), so every seeded spot needs one or
-- local stacks and CI deal nothing. The Wikimedia photos live already uses
-- (public/venues) come with the credit /credits must show; every other spot
-- points at the app icon, a placeholder that exists and is not an own photo.
update spots set photo_url = '/venues/10000000-0000-0000-0000-000000000003.webp', photo_source = 'wikimedia', photo_attribution = 'Jackardsiffant / Wikimedia Commons / CC BY 3.0'
  where id = '10000000-0000-0000-0000-000000000003' and photo_url is null;
update spots set photo_url = '/venues/30000000-0000-0000-0000-000000000004.webp', photo_source = 'wikimedia', photo_attribution = 'Chris Olszewski / Wikimedia Commons / CC BY-SA 4.0'
  where id = '30000000-0000-0000-0000-000000000004' and photo_url is null;
update spots set photo_url = '/venues/40000000-0000-0000-0000-000000000001.webp', photo_source = 'wikimedia', photo_attribution = 'MaryJaneB / Wikimedia Commons / CC BY-SA 4.0'
  where id = '40000000-0000-0000-0000-000000000001' and photo_url is null;
update spots set photo_url = '/venues/40000000-0000-0000-0000-000000000002.webp', photo_source = 'wikimedia', photo_attribution = 'Safasaleem / Wikimedia Commons / CC BY-SA 4.0'
  where id = '40000000-0000-0000-0000-000000000002' and photo_url is null;
update spots set photo_url = '/venues/50000000-0000-0000-0000-000000000001.webp', photo_source = 'wikimedia', photo_attribution = 'JSPhotography2016 / Wikimedia Commons / CC BY-SA 4.0'
  where id = '50000000-0000-0000-0000-000000000001' and photo_url is null;
update spots set photo_url = '/venues/50000000-0000-0000-0000-000000000003.webp', photo_source = 'wikimedia', photo_attribution = 'Francisco Anzola / Wikimedia Commons / CC BY 3.0'
  where id = '50000000-0000-0000-0000-000000000003' and photo_url is null;
-- A real venue photo, not the app icon: the icon read as a big "D" card in every screenshot.
update spots set photo_url = '/venues/70000000-0000-0000-0000-000000000001.webp'
  where source = 'curated' and photo_url is null and google_place_id is null
    and id::text not like 'e2e00000-%'; -- the photo-less fixtures stay photo-less
