"""Offline tests for Inkling's pure logic (src/logic.lua) under Lua 5.4 via lupa.

  python3 tests/test_logic.py   (run bundle.py first for the smoke test; needs: pip install lupa)
"""
import os, sys, traceback
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
lua = lua54.LuaRuntime(encoding=None)
L = lua.execute(open(os.path.join(HERE, '..', 'src', 'logic.lua'), 'rb').read())
B = lua.eval(b'function(...) return string.char(...) end')
T = lua.eval(b'function() return {} end')
H = 3600


def tbl(**kw):
    t = T()
    for k, v in kw.items():
        t[k.encode()] = v.encode() if isinstance(v, str) else v
    return t


def ds_bytes(uid, attrs):
    out = [0, *uid]
    for aid, val in attrs:
        v = val.encode()
        out += [aid, len(v) & 255, len(v) >> 8, *v]
    return B(*out)


def item(app, title='', msg='', cat=0, date=None):
    return tbl(app=app, title=title, msg=msg, cat=cat, **({'date': date} if date is not None else {}))


NOW = L.parse_date(b'20261130T210500')
NO_RULES = L.rules_parse(b'')


def store_with(*items):
    s = L.store_new()
    for i, it in enumerate(items):
        uid = B(i + 1, 0, 0, 0)
        L.store_add(s, tbl(event=0, flags=0, cat=it[b'cat'] or 0, count=1, uid=uid))
        f = tbl(uid=uid, app=it[b'app'], title=it[b'title'], msg=it[b'msg'])
        if it[b'date'] is not None:
            f[b'date'] = it[b'date']
        L.store_fill(s, f)
    return s


# ---------------------------------------------------------------- parsing
def test_parse_ns():
    n = L.parse_ns(B(0x00, 0x10, 0x04, 0x14, 0x4b, 0, 0, 0))
    assert (n[b'event'], n[b'flags'], n[b'cat'], n[b'count']) == (0, 0x10, 4, 20)
    assert n[b'uid'] == bytes([0x4b, 0, 0, 0])


def test_parse_ds_full():
    d = L.parse_ds(ds_bytes([7, 0, 0, 0], [(0, 'net.whatsapp.WhatsApp'), (1, 'Sam'), (3, 'Hi'), (5, '20261130T210500')]))
    assert d[b'uid'] == bytes([7, 0, 0, 0])
    assert (d[b'app'], d[b'title'], d[b'msg']) == (b'net.whatsapp.WhatsApp', b'Sam', b'Hi')
    assert d[b'date'] == NOW


def test_parse_ds_partial():
    full = ds_bytes([7, 0, 0, 0], [(0, 'net.whatsapp.WhatsApp'), (1, 'Sam')])
    cut = lua.eval(b'function(s) return s:sub(1, #s - 3) end')(full)
    d, err = L.parse_ds(cut)
    assert d is None and err == b'partial'


def test_parse_date_bad():
    assert L.parse_date(b'garbage') is None


# ---------------------------------------------------------------- classify
def test_classify_order():
    c = lambda it, r=NO_RULES: L.classify(it, r)
    assert c(item('com.reddit.Reddit', 'Breaking News')) == b'hide'
    assert c(item('com.example.dialer', cat=1)) == b'needs'          # IncomingCall
    assert c(item('com.apple.MobileSMS', 'Sam')) == b'needs'
    assert c(item('com.tinyspeck.chatlyio', '#general')) == b'other'
    assert c(item('com.tinyspeck.chatlyio', 'Ana in #deals')) == b'other'
    assert c(item('com.tinyspeck.chatlyio', 'Alex')) == b'needs'
    assert c(item('com.google.Gmail', 'Jordan')) == b'other'
    assert c(item('com.example.news', cat=7)) == b'hide'               # News category
    assert c(item('com.apple.mobilecal', 'Team standup', cat=5)) == b'needs'
    rules = L.rules_parse(b'other\tnet.whatsapp.WhatsApp\tGroup\n')
    assert c(item('net.whatsapp.WhatsApp', 'Group'), rules) == b'other'
    assert c(item('net.whatsapp.WhatsApp', 'Sam'), rules) == b'needs'
    rules = L.rules_parse(b'hide\tcom.google.Gmail\t\n')
    assert c(item('com.google.Gmail', 'Jordan'), rules) == b'hide'


# ---------------------------------------------------------------- lists
def lists(store, seen=None, next_event=None, rules=NO_RULES):
    return L.lists(store, rules, NOW, seen or T(), next_event)


def test_need_window():
    s = store_with(item('com.apple.MobileSMS', 'Old', 'x', date=NOW - 3 * H),
                   item('com.apple.MobileSMS', 'New', 'y', date=NOW - 1 * H))
    r = lists(s)
    assert len(r[b'needs']) == 1 and r[b'needs'][1][b'title'] == b'New'
    assert len(r[b'earlier']) == 1 and r[b'earlier'][1][b'title'] == b'Old'


def test_need_window_missing_date():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi'))
    assert len(lists(s)[b'needs']) == 1


def test_seen_moves_to_earlier():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 60))
    seen = T()
    first = lists(s)[b'needs'][1]
    seen[L.seen_key(first)] = True
    r = lists(s, seen)
    assert len(r[b'needs']) == 0 and len(r[b'earlier']) == 1


def test_meeting_in_10_min_is_need():
    s = store_with()
    r = lists(s, next_event=tbl(title='Team standup', start=NOW + 9 * 60))
    assert len(r[b'needs']) == 1 and r[b'needs'][1][b'title'] == b'Team standup'
    r = lists(s, next_event=tbl(title='Later', start=NOW + 30 * 60))
    assert len(r[b'needs']) == 0


def test_hidden_not_counted():
    s = store_with(item('com.reddit.Reddit', 'News', 'x', date=NOW),
                   item('com.google.Gmail', 'Jordan', 'y', date=NOW),
                   item('com.ramp.Ramp.ios', 'Approved', 'z', date=NOW))
    r = lists(s)
    assert r[b'others'] == 2 and len(r[b'needs']) == 0


def test_store_remove_unknown_uid():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi'))
    L.store_remove(s, B(9, 9, 9, 9))
    assert len(lists(s)[b'needs']) == 1
    L.store_remove(s, B(1, 0, 0, 0))
    assert len(lists(s)[b'needs']) == 0


# ---------------------------------------------------------------- header
def test_header_checking_while_queue_nonempty():
    h = L.header(b'up', 12, lists(store_with()), NOW, True)
    assert h[b'kind'] == b'checking' and h[b'text'] == 'Checking your phone…'.encode()


def test_header_offline_beats_clear():
    h = L.header(b'down', 0, lists(store_with()), NOW - 600, True)
    assert h[b'kind'] == b'offline' and h[b'text'] == "Can't see your phone".encode()


def test_header_clear_and_counts():
    assert L.header(b'up', 0, lists(store_with()), NOW, True)[b'text'] == b'Nothing needs you.'
    one = lists(store_with(item('com.apple.MobileSMS', 'Sam', 'Hi')))
    assert L.header(b'up', 0, one, NOW, True)[b'text'] == b'1 person needs you'
    two = lists(store_with(item('com.apple.MobileSMS', 'Sam', 'Hi'), item('net.whatsapp.WhatsApp', 'Mum', 'x')))
    assert L.header(b'up', 0, two, NOW, True)[b'text'] == b'2 people need you'


def test_header_calendar_never_blocks():
    # calendar state is not an input: a clear store with no next event is still clear
    h = L.header(b'up', 0, lists(store_with(), next_event=None), NOW, True)
    assert h[b'kind'] == b'clear'


# ---------------------------------------------------------------- review fixes
def raw_store(cat, flags=0, arrived=None):
    s = L.store_new()
    L.store_add(s, tbl(event=0, flags=flags, cat=cat, count=1, uid=B(1, 0, 0, 0)), arrived)
    return s


def test_unfilled_social_is_unsure():                     # C1
    r = lists(raw_store(4))
    assert r[b'unresolved'] == 1
    h = L.header(b'up', 0, r, NOW, True)
    assert h[b'kind'] == b'unsure' and h[b'text'] == b"Couldn't read 1 notification"


def test_unfilled_call_is_need():                         # C1 (v0.8: a missed call; ringing calls get the call screen)
    r = lists(raw_store(2))
    assert len(r[b'needs']) == 1 and r[b'needs'][1][b'app'] == b'com.apple.mobilephone'


def test_unfilled_other_category_ignored():
    r = lists(raw_store(0))
    assert r[b'unresolved'] == 0 and r[b'others'] == 0 and len(r[b'needs']) == 0


def test_live_arrival_beats_phone_date():                 # I2: phone clock/zone 3 h behind
    s = L.store_new()
    uid = B(1, 0, 0, 0)
    L.store_add(s, tbl(event=0, flags=0, cat=4, count=1, uid=uid), NOW)
    L.store_fill(s, tbl(uid=uid, app='net.whatsapp.WhatsApp', title='Sam', msg='Hi', date=NOW - 3 * H))
    assert len(lists(s)[b'needs']) == 1


def test_preexisting_uses_phone_date():                   # replayed: Date decides
    s = L.store_new()
    uid = B(1, 0, 0, 0)
    L.store_add(s, tbl(event=0, flags=0x04, cat=4, count=1, uid=uid), NOW)
    L.store_fill(s, tbl(uid=uid, app='net.whatsapp.WhatsApp', title='Sam', msg='Hi', date=NOW - 3 * H))
    assert len(lists(s)[b'needs']) == 0 and len(lists(s)[b'earlier']) == 1


def test_future_date_is_fresh():                          # I2
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW + 5 * H))
    assert len(lists(s)[b'needs']) == 1


def test_seen_key_includes_date():                        # I3
    a = item('com.apple.MobileSMS', 'Sam', 'ok', date=NOW - 3000)
    b = item('com.apple.MobileSMS', 'Sam', 'ok', date=NOW - 60)
    assert L.seen_key(a) != L.seen_key(b)


def test_header_not_settled_is_checking():                # I1
    h = L.header(b'up', 0, lists(store_with()), NOW, False)
    assert h[b'kind'] == b'checking'


def test_header_connecting():                             # M8
    h = L.header(b'connecting', 0, lists(store_with()), NOW, True)
    assert h[b'kind'] == b'connecting' and h[b'text'] == 'Connecting to your phone…'.encode()


def test_rules_crlf():
    r = L.rules_parse(b'hide\tcom.google.Gmail\t\r\n')
    assert L.classify(item('com.google.Gmail', 'x'), r) == b'hide'


# ---------------------------------------------------------------- v0.3 (device photos)
def test_clean_strips_emoji():                            # "Sam ♥️" rendered as two boxes
    assert L.clean('Sam ♥️'.encode()) == b'Sam'
    assert L.clean('ok 👍 see you'.encode()) == b'ok see you'
    assert L.clean('café'.encode()) == 'café'.encode()      # accented letters stay


def test_unknown_number_is_not_a_person():                # "+1 (332) 220-1736", "670-0"
    assert L.classify(item('com.apple.MobileSMS', '+1 (332) 220-1736'), NO_RULES) == b'other'
    assert L.classify(item('com.apple.MobileSMS', '670-0'), NO_RULES) == b'other'
    assert L.classify(item('com.apple.MobileSMS', 'Sam'), NO_RULES) == b'needs'


def test_needs_grouped_by_person():                       # three "Hi" from Sam = one person
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 600),
                   item('com.apple.MobileSMS', 'Sam', 'Call me', date=NOW - 60),
                   item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 1200),
                   item('net.whatsapp.WhatsApp', 'Mum', 'x', date=NOW - 30))
    r = lists(s)
    assert len(r[b'needs']) == 2
    sam = [g for g in r[b'needs'].values() if g[b'title'] == b'Sam'][0]
    assert sam[b'count'] == 3 and sam[b'msg'] == b'Call me'
    assert L.header(b'up', 0, r, NOW, True)[b'text'] == b'2 people need you'


def test_same_person_across_apps_merged():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 600),
                   item('net.whatsapp.WhatsApp', 'Sam', 'Call me', date=NOW - 60))
    r = lists(s)
    assert len(r[b'needs']) == 1
    g = r[b'needs'][1]
    assert g[b'count'] == 2 and g[b'msg'] == b'Call me'
    assert set(g[b'apps'].values()) == {b'com.apple.MobileSMS', b'net.whatsapp.WhatsApp'}


def test_seen_group_clears_person():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 600),
                   item('com.apple.MobileSMS', 'Sam', 'Call me', date=NOW - 60))
    seen = T()
    g = lists(s)[b'needs'][1]
    for it in g[b'items'].values():
        seen[L.seen_key(it)] = True
    assert len(lists(s, seen)[b'needs']) == 0


def test_others_grouped_by_app():                         # 50 others -> a few app rows
    s = store_with(item('com.google.Gmail', 'Jordan', 'a', date=NOW - 60),
                   item('com.google.Gmail', 'Meta', 'b', date=NOW - 30),
                   item('com.ramp.Ramp.ios', 'Approved', 'c', date=NOW - 10))
    r = lists(s)
    assert r[b'others'] == 3
    apps = {g[b'app']: g[b'count'] for g in r[b'other_groups'].values()}
    assert apps == {b'com.google.Gmail': 2, b'com.ramp.Ramp.ios': 1}


# ---------------------------------------------------------------- v0.4: app names + calendar
def test_app_request_bytes():
    assert L.app_request(b'co.anysphere.sand') == b'\x01co.anysphere.sand\x00\x00'


def test_parse_app_reply():
    reply = B(1, *b'co.anysphere.sand', 0, 0, 4, 0, *b'Muse')
    d = L.parse_ds(reply)
    assert d[b'kind'] == b'app' and d[b'app'] == b'co.anysphere.sand' and d[b'name'] == b'Muse'


def test_parse_app_reply_partial():
    reply = B(1, *b'co.anysphere.sand', 0, 0, 4, 0, *b'Mu')
    d, err = L.parse_ds(reply)
    assert d is None and err == b'partial'


def test_calendar_alert_goes_under_the_clock():
    s = store_with(item('com.google.calendar', 'Team standup', 'Today at 14:30', cat=5, date=NOW - 60),
                   item('com.google.calendar', 'Older', 'Today at 9:00', cat=5, date=NOW - 3 * H))
    r = lists(s)
    assert len(r[b'needs']) == 0 and r[b'others'] == 0          # not a person, not "can wait"
    assert r[b'calendar'][b'title'] == b'Team standup'
    assert L.header(b'up', 0, r, NOW, True)[b'kind'] == b'clear'


def test_no_recent_calendar_alert():
    s = store_with(item('com.google.calendar', 'Older', 'x', cat=5, date=NOW - 3 * H))
    assert lists(s)[b'calendar'] is None


# ---------------------------------------------------------------- v0.8: calls, focus, insights
def test_ringing_call_is_separate():
    s = store_with(item('com.apple.mobilephone', 'Mum', '', cat=1, date=NOW - 5),
                   item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 60))
    r = lists(s)
    assert r[b'call'][b'title'] == b'Mum'
    assert all(g[b'title'] != b'Mum' for g in r[b'needs'].values())   # not also a "needs" row


def test_unread_ringing_call_still_shows():
    r = lists(raw_store(1))
    assert r[b'call'] is not None


def test_missed_call_stays_a_need():
    s = store_with(item('com.apple.mobilephone', 'Mum', 'Missed call', cat=2, date=NOW - 60))
    r = lists(s)
    assert r[b'call'] is None and len(r[b'needs']) == 1


def test_focus_holds_back_people():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 60),
                   item('com.tinyspeck.chatlyio', 'Alex', 'call?', date=NOW - 30))
    r = L.focus(lists(s), NO_RULES)
    assert len(r[b'needs']) == 0 and r[b'held'] == 2
    h = L.header(b'up', 0, r, NOW, True, NOW + 1800)
    assert h[b'kind'] == b'focus' and h[b'text'] == b'Focusing until 21:35'


def test_focus_lets_always_show_and_missed_calls_through():
    rules = L.rules_parse(b'needs\tcom.apple.MobileSMS\tSam\n')
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 60),
                   item('com.apple.mobilephone', 'Mum', 'Missed call', cat=2, date=NOW - 30),
                   item('com.tinyspeck.chatlyio', 'Alex', 'call?', date=NOW - 30))
    r = L.focus(L.lists(s, rules, NOW, T(), None), rules)
    names = sorted(g[b'title'] for g in r[b'needs'].values())
    assert names == [b'Mum', b'Sam'] and r[b'held'] == 1
    assert L.header(b'up', 0, r, NOW, True, NOW + 1800)[b'kind'] == b'needs'


def test_focus_over_means_normal():
    s = store_with(item('com.apple.MobileSMS', 'Sam', 'Hi', date=NOW - 60))
    h = L.header(b'up', 0, lists(s), NOW, True, NOW - 1)
    assert h[b'kind'] == b'needs'


def test_insights_count_and_rank():
    ins = L.insights_parse(b'')
    day = NOW // 86400
    for app in (b'com.google.Gmail', b'com.google.Gmail', b'com.tinyspeck.chatlyio', b'com.google.Gmail'):
        L.insights_add(ins, day, app)
    L.insights_add(ins, day - 1, b'com.google.Gmail')
    top = L.insights_top(ins, day)
    assert [(t[b'app'], t[b'today'], t[b'week']) for t in top.values()] == [
        (b'com.google.Gmail', 3, 4), (b'com.tinyspeck.chatlyio', 1, 1)]


def test_insights_roundtrip_and_prune():
    ins = L.insights_parse(b'')
    day = NOW // 86400
    L.insights_add(ins, day, b'com.google.Gmail')
    L.insights_add(ins, day - 9, b'com.old.App')                 # older than a week: pruned
    text = L.insights_text(ins, day)
    assert b'com.old.App' not in text
    again = L.insights_parse(text)
    assert L.insights_top(again, day)[1][b'today'] == 1


def test_rules_roundtrip():
    text = b'needs\tcom.google.Gmail\tJordan\nhide\tcom.kalshi.mobile\t\n'
    assert L.rules_text(L.rules_parse(text)) == text


if __name__ == '__main__':
    tests = [(n, f) for n, f in sorted(globals().items()) if n.startswith('test_')]
    failed = 0
    for n, f in tests:
        try:
            f()
            print('PASS', n)
        except Exception:
            failed += 1
            print('FAIL', n)
            traceback.print_exc(limit=1)
    print(f'{len(tests) - failed}/{len(tests)} passed')
    sys.exit(1 if failed else 0)
