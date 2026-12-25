# عقد المزامنة - للجهة اللي بتستضيف على Vercel

الملف: `server/vercel/api/sync.js` في ريبو التطبيق (`mahmoud8506/dr-mohamed-clinic`).
من غير أي مكتبات، Node 18+، بيستخدم `fetch` بس.

## المتغيرات المطلوبة على Vercel

| المتغير | القيمة |
| --- | --- |
| `TURSO_URL` | `libsql://clinic-abdelhafez-clinic.aws-eu-central-1.turso.io` |
| `TURSO_TOKEN` | توكن Turso (سر، متحطش في الريبو ولا في التطبيق) |
| `SYNC_KEY` | مفتاح طويل عشوائي بيتحط في التطبيق على كل جهاز (اسم بديل مقبول: `CLINIC_SYNC_KEY`) |

الملف لازم يبقى على المسار `api/sync.js` في مشروع Vercel، فالرابط يبقى:

```
https://<project>.vercel.app/api/sync
```

## الطلبات

كلها JSON. الـCORS مفتوح (`*`) والهيدر المسموح `x-sync-key`.

### 1) فحص الصحة

```
GET /api/sync?action=ping
```

```json
{ "ok": true, "tables": 6, "now": "2026-12-25T18:00:00.000Z" }
```

بدون مفتاح. لو رجع `ok:false` يبقى `TURSO_URL`/`TURSO_TOKEN` مش متظبطين.

### 2) إنشاء الجداول (مرة واحدة، وآمن يتكرر)

```
POST /api/sync?action=init
x-sync-key: <SYNC_KEY>
```

```json
{ "ok": true }
```

### 3) المزامنة

```
POST /api/sync
x-sync-key: <SYNC_KEY>
content-type: application/json
```

الطلب:

```json
{
  "since": "2026-12-25T10:00:00.000Z",
  "rows": {
    "bookings": [
      { "id": "bk1", "ref": "A-101", "patient_name": "سارة", "updated_at": "2026-12-25T17:00:00.000Z", "deleted": 0 }
    ]
  }
}
```

- `since`: وقت آخر رد من السيرفر (`now`)، أو `null` في أول مرة.
- `rows`: الجداول اللي عليها تغييرات. الجداول: `patients`, `bookings`,
  `visit_types`, `notifications`, `booking_log`, `settings`.

الرد:

```json
{
  "now": "2026-12-25T18:00:00.000Z",
  "rows": {
    "patients": [], "bookings": [ … ], "visit_types": [],
    "notifications": [], "booking_log": [], "settings": []
  }
}
```

- `now` هو اللي التطبيق بيبعته `since` في المرة الجاية.
- كل صف راجع زي ما هو في قاعدة البيانات، بأسماء الأعمدة نفسها.

### الأخطاء

| الحالة | المعنى |
| --- | --- |
| `401 {"error":"unauthorized"}` | مفتاح غلط أو `SYNC_KEY` مش متظبط |
| `500 {"error":"…"}` | Turso رفض أو الشبكة قطعت - التطبيق بيعتبر ده «مفيش نت» ويعيد لوحده |

## ملاحظات

- المفتاح `SYNC_KEY` هو اللي بيتحط في التطبيق على جهاز الطبيب وجهاز السكرتيرة
  (إدارة العيادة ← مزامنة العيادة). لو اتغير، بيتغير في الأجهزة.
- توكن Turso ما بيخرجش من دالة Vercel أبداً.
- `action=sql` موجود لأي استعلام إداري لمرة واحدة، وبيحتاج نفس المفتاح.
- التطبيق بيشتغل عادي بدون أي من ده: قاعدة البيانات المحلية هي الأصل،
  والمزامنة بتحصل لما النت يكون موجود.
