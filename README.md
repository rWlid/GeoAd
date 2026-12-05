# GeoAd · جيو آد

**See what's on offer around you, order it, and pick it up in minutes.**

GeoAd is an Arabic-first marketplace built around a map. Stores pin their offers to their branches, including
food trucks and other mobile branches that move around the city. Customers see what's nearby and open right now,
and order for pickup. GeoAd holds the money until the order is in the customer's hand.

Built with **Flutter** and **Supabase**.

---

## How an order works

1. **The customer opens the map** and sees pins for branches with active offers within 2 km.
2. **They order.** The store has **5 minutes** to accept, or the order expires by itself.
3. **They pay within 5 minutes.** The stock is taken, and GeoAd holds the money in **escrow**.
4. **They get a 4-digit handover code** that only they can see.
5. **At pickup the seller types the code.** The order is done, and the money is released to the store.
6. **They rate the visit and each item.**

The customer can cancel before pickup and get a refund. If something goes wrong with a paid order, they open a
**dispute**: the money stays frozen while an admin talks to both sides and decides who gets it.

---

## Accounts

Every account chooses **customer** or **store** once, when it signs up. That choice can't be changed later, so
to sell, sign up with a different number as a store.

| Account | What it can do |
|---|---|
| 🛍️ **Customer** | Browse the map with filters, search and a distance dial. Order, pay, cancel, chat with stores, rate orders. |
| 🏪 **Store** | Manage products, branches and stock per branch. Post offers, handle orders against the clock, see sales analytics. |
| 🛡️ **Admin** | See reports, block users, hide ads, decide disputes. |

A store can give a **mobile branch** (a food truck, for example) to a **driver**: a customer account whose phone
number the store enters. The driver gets a "share location" switch, and the truck's pin follows their phone.

---

## How it's built

**The rule behind the design: the app can be tampered with, the database can't.** Every rule that protects
money, stock or privacy lives in Postgres:

- **Row Level Security** decides who reads which row. For example, only the customer can read the handover code.
- **The app can't write orders, chats, reviews or disputes directly.** Each change goes through a SQL function
  (`place_order`, `pay_order`, `confirm_handover`, …) that checks the user, the status, the deadline and the
  stock.
- **`pg_cron`** expires late orders every 30 seconds.

---

## Getting started

You need Flutter 3.x, a Supabase project, a Google Maps API key for Android, and an Android device or emulator.

```bash
flutter pub get
cp env/dev.example.json env/dev.json      # fill in your Supabase URL and anon key
```

Add your Maps key to `android/local.properties`:
```properties
MAPS_API_KEY=your-google-maps-key
```

Run the files in `supabase/migrations/` in filename order (SQL Editor or `supabase db push`). Then start the app:
```bash
flutter run --dart-define-from-file=env/dev.json
```
In VS Code, the **GeoAd (dev)** launch configuration passes that flag for you.

### Trying it out
Sign in with any `05XXXXXXXX` number. The code is always **`1234`**.

| Demo account | Phone |
|---|---|
| Store (أبو فهد) | `0551234567` |
| Customer (نورة) | `0534445566` |
| Admin | `0500000000`: sign in once, then run `supabase/admin_seed.sql` |

To fill the sales charts with sample data, run `supabase/seed/sales_demo.sql`. `sales_demo_delete.sql` removes it
again.

---

## Project layout

```
lib/
├── auth/       sign in, OTP, profile setup       ├── orders/     orders, payment, handover, disputes
├── map/        map, pins, filters                ├── ratings/    ratings and reviews
├── stores/     store and offer pages             ├── messages/   chats
├── seller/     products, branches, offers, stats ├── account/    my account, driver card
├── admin/      the admin area                    └── shared/     digits, hours, prices, images

supabase/
├── migrations/  the database, step by step (run in order)
├── tests/       SQL checks for the security rules
└── seed/        demo data
```

## Testing

Each file in `supabase/tests/` acts as different users, tries both allowed and forbidden actions, and rolls
everything back. Paste it into the SQL Editor and run it. If every check passes, it finishes with no error.
Otherwise it stops with `CHECK FAILED: …`. For the app, run `flutter analyze`.

## Contributing

- Change the database with a **new** migration file. Never edit one that has already run.
- Put rules that protect money, stock or privacy in SQL, not only in the app.
- Work on one branch per feature, merged through a pull request.

---

## Status

GeoAd is a learning project. It works end to end, with these limits:

- **Sign-in and payment are simulated.** The code is always `1234` and no real money moves. Real SMS
  verification has to come before real users.
- **Android only for now.** The Google Maps key isn't set up for iOS yet.
- **Some tables were created outside these migrations**, so a fresh database can't be built from them alone yet.
