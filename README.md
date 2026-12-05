# GeoAd · جيو آد

**See what's on offer around you, order it, and pick it up in minutes.**

GeoAd is an Arabic-first marketplace built around a map. Stores pin their offers to their branches, and that
includes food trucks and other mobile branches that move around the city. Customers open the map, see what's
nearby and open right now, and order for pickup. GeoAd holds the money until the customer has the order in
hand.

Built with **Flutter** and **Supabase**.

---

## The story of one order

The easiest way to understand GeoAd is to follow a single order.

1. **Noura opens the map.** Pins appear for branches within 2 km that have an active offer. A food truck shows
   up only while its driver is sharing their location, and it moves as the driver does.
2. **She taps a pin.** A sheet shows the store, its rating, whether it's open now and its offers. She orders two
   items.
3. **The store has 5 minutes to accept.** If it doesn't answer, the order expires by itself. A clock inside the
   database closes late orders every 30 seconds.
4. **Noura has 5 minutes to pay.** The stock is taken at that moment, and the money goes into **escrow**: GeoAd
   holds it, not the store.
5. **She gets a 4-digit handover code** that only she can see.
6. **At the counter she gives the code to the seller,** who types it in. The code is right, so the order is done
   and the money is released to the store. The code is what proves Noura was there.
7. **She rates the visit** on quality, price, speed and service, and rates each item. The store's averages show
   on its page.

If something goes wrong before pickup, Noura can cancel and get a refund, and the stock goes back. If there's a
problem with a paid order, she opens a **dispute**: the money stays frozen while an admin talks to both sides in
a support chat and decides who gets it.

---

## What each person can do

### 🛍️ Customers
- Browse a live map of nearby offers, with a distance dial, filters and search
- See opening hours, including branches that close after midnight
- Order for pickup, pay (simulated), cancel with a reason, and get a refund
- Chat with stores and rate orders and products
- Get in-app notifications at every step of an order

### 🏪 Stores
- Manage products and services, with photos, prices and stock **per branch**
- Run **fixed** branches (an address and opening hours) and **mobile** branches (location comes from the driver's
  phone)
- Create offers that link products to branches, and switch them on or off
- Accept or reject orders against the clock and confirm pickups with the customer's code
- See **sales analytics**: revenue, best day and hour, top products and branch comparison, for the last 7 days,
  30 days or all time

### 🚚 Drivers
- A driver is any account whose phone number a store has assigned to a mobile branch
- One switch shares their location, which updates every 30 seconds while the app is open

### 🛡️ Admin
- Reports: users, active ads, orders by status, and where the money is now
- Block users, hide ads, browse every order
- Decide disputes (refund the customer or release the money to the store) through a three-way support chat

---

## How it's built

```
┌──────────────────────┐         ┌───────────────────────────────────────┐
│   Flutter app        │         │   Supabase                            │
│                      │  reads  │                                       │
│   Arabic, RTL        │────────►│   Postgres tables + Row Level Security│
│   Google Maps        │         │                                       │
│                      │  calls  │   SQL functions: place_order,         │
│                      │────────►│   pay_order, confirm_handover, ...    │
│                      │         │                                       │
│                      │         │   pg_cron: expires late orders        │
│                      │         │   Storage: logos and product photos   │
└──────────────────────┘         └───────────────────────────────────────┘
```

**The one rule behind the design: the app can be tampered with, the database can't.**

Anyone can modify an app or call an API directly, so every rule that matters lives in Postgres.

- **Row Level Security** decides who can read each row. A customer sees their own orders, and only the customer
  can read the handover code. Customers see a store's name and logo through a view, never the owner's phone.
- **The app can't write orders, chats, reviews or disputes directly.** Every change goes through a SQL function
  that checks who's asking, the order's status, the deadline and the stock. Each function locks the order row
  first, so two actions on the same order can't happen at the same moment.
- **Admins and blocked users live in their own tables**, not as columns on `profiles`, because users can edit their
  own profile row.
- **Order lines copy each product's name and price** when the order is placed, so editing or deleting a product
  never changes an old order.

---

## Getting started

### What you need
- [Flutter](https://docs.flutter.dev/get-started/install) 3.x (Dart SDK `^3.13.4`)
- A [Supabase](https://supabase.com) project
- A [Google Maps](https://developers.google.com/maps/documentation/android-sdk/get-api-key) API key for Android
- An Android device or emulator

### 1. Install the packages
```bash
flutter pub get
```

### 2. Connect to Supabase
Copy the template and fill in your project's URL and anon key. You'll find both under **Project Settings → API**
in Supabase.
```bash
cp env/dev.example.json env/dev.json
```
`env/dev.json` is gitignored, so your keys never reach the repository.

### 3. Add the Google Maps key
Add this line to `android/local.properties`, which is also gitignored:
```properties
MAPS_API_KEY=your-google-maps-key
```

### 4. Set up the database
Run the files in `supabase/migrations/` **in filename order**, either in the Supabase SQL Editor or with the
Supabase CLI:
```bash
supabase db push
```
The orders migration turns on the `pg_cron` extension, which runs the clock that expires late orders.

### 5. Run it
```bash
flutter run --dart-define-from-file=env/dev.json
```
In VS Code, the **GeoAd (dev)** launch configuration passes that flag for you.

---

## Trying it out

Sign in with any Saudi mobile number (`05XXXXXXXX`). The verification code is always **`1234`**. Arabic digits
work too: `١٢٣٤`.

The tests and demo data use these accounts:

| Role | Phone |
|---|---|
| Store (أبو فهد) | `0551234567` |
| Customer (نورة) | `0534445566` |
| Admin | `0500000000` |

To make the admin account work, sign in once as `0500000000`, then run `supabase/admin_seed.sql` in the SQL
Editor.

To see the sales charts with data, run `supabase/seed/sales_demo.sql`. It adds 20 completed orders spread over the
last four weeks. `supabase/seed/sales_demo_delete.sql` removes exactly those orders again.

---

## Project layout

```
lib/
├── main.dart            app start-up; sends each account to the right screen
├── home_screen.dart     the five tabs
├── auth/                sign in, OTP, profile setup, blocked screen
├── map/                 the map, pins, filters, distance dial, branch sheet
├── stores/              store page, offer page, store rating card
├── seller/              products, branches, offers, sales analytics
├── orders/              orders, payment, handover, cancel, disputes, notifications
├── ratings/             rating sheet, stars, review boxes
├── messages/            customer–store chats, dispute support chat
├── account/             my account, driver card
├── admin/               the admin area
└── shared/              helpers used everywhere: Arabic digits, opening hours, prices, images

supabase/
├── migrations/          the database, built step by step (run in order)
├── tests/               SQL checks for the security rules
├── seed/                demo sales data
└── admin_seed.sql       makes 0500000000 the admin
```

Each feature folder in `lib/` has a matching migration in `supabase/migrations/`. For example, `lib/orders/` goes
with `20261127120000_orders.sql`.

---

## Testing

The security rules are tested in SQL. Each file in `supabase/tests/` acts as different users (the store, the
customer and the admin) and tries both allowed and forbidden actions. It then rolls everything back, so it leaves
no trace.

Paste a file into the SQL Editor and run it. If every check passes, it finishes with no error. If a check fails,
it stops with `CHECK FAILED: …` and says which one.

| File | Checks |
|---|---|
| `admin_test.sql` | Blocking, hiding ads, disputes, who can see what |
| `messages_test.sql` | Chat requests, blocking, deleting, muting |
| `seller_stats_test.sql` | Sales numbers, time zones, branch filter |

On the app side, run `flutter analyze`.

---

## Working on GeoAd

- **Change the database with a new migration file.** Never edit a migration that has already run, and avoid
  clicking changes into the Supabase dashboard. The files are the only record of how the database was built.
- **Put new rules in the database first.** If a rule protects money, stock or privacy, it belongs in a SQL
  function or an RLS policy. A check in the app alone isn't enough.
- **Database errors are short English codes** (`not_allowed`, `wrong_status`, …). The app turns them into Arabic in
  one place, so the wording stays consistent.
- **Use one branch per feature** (`feature/orders`, `feature/messages`, …), merged through a pull request.

---

## Status

GeoAd is a learning project. The marketplace works end to end, but some parts are simulated or not built yet:

- **Sign-in is simulated.** The code is always `1234` and the password is built from the phone number, so
  anyone who knows a phone number can sign in as that account, including the admin. Real SMS verification
  has to replace this before real users join.
- **Payment is simulated.** Escrow, refunds and releases are tracked in the database, but no real money moves.
- **Android only for now.** The iOS project builds, but the Google Maps key isn't set up for iOS yet.
- **The database can't be built from the migrations alone yet.** The `profiles`, `products`, `locations`,
  `ad_locations` and `categories` tables come from an earlier version of the project, and no migration here
  creates them. A baseline migration would fix this.
- **The map loads every branch** and filters by distance on the phone. That's fine at this size. At scale,
  filtering would move into the database.
