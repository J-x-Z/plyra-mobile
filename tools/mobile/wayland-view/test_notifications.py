# SPDX-License-Identifier: GPL-3.0-only
"""Isolated tests for session notifications. Does not access a session bus."""
import unittest

from notifications import Notices


class NotificationTests(unittest.TestCase):
    def setUp(self):
        self.messages, self.signals, self.time = [], [], 10
        self.service = Notices(self.messages.append, lambda *parts: self.signals.append(parts),
                               lambda: self.time)

    def post(self, owner=':1.4', replace=0, timeout=0):
        return self.service.notify(owner, 'Calendar', replace, 'Meeting', 'Office\nSouth',
                                   [('open-dialog', 'Details')], 1, timeout)

    def test_only_original_connection_can_replace_or_close(self):
        first = self.post()
        with self.assertRaises(ValueError):
            self.post(owner=':1.5', replace=first)
        with self.assertRaises(ValueError):
            self.service.close(first, 3, ':1.5')
        self.service.close(first, 3, ':1.4')
        self.assertEqual(self.signals, [(':1.4', b'NotificationClosed', first, 3)])

    def test_replacement_blocks_old_action(self):
        first = self.post()
        original = self.messages[-1]
        self.assertEqual(self.post(replace=first), first)
        self.assertNotIn('open-dialog', str(original))
        old = dict(event='action', id=first, serial=original['serial'], action='a0')
        self.service.reply(old)
        self.assertFalse(self.signals)
        new = dict(old, serial=self.messages[-1]['serial'])
        self.service.reply(new)
        self.service.reply(new)
        self.assertEqual(self.signals, [(':1.4', b'ActionInvoked', first, 'open-dialog'),
                                        (':1.4', b'NotificationClosed', first, 2)])

    def test_expiry_never_uses_wall_clock(self):
        persistent = self.post()
        brief = self.post(timeout=500)
        self.time += .6
        self.service.expire()
        self.assertEqual(self.signals, [(':1.4', b'NotificationClosed', brief, 1)])
        self.assertEqual(list(self.service.rows), [persistent])

    def test_bounded_literal_text_and_action_count(self):
        self.service.notify(':1.25', 'A', 0, 'Pay\u202e\nnow', 'a' * 4096,
                            [(str(i), str(i)) for i in range(6)], 1, 0)
        message = self.messages[-1]
        self.assertEqual(message['title'], 'Pay now')
        self.assertEqual(len(message['body']), 512)
        self.assertEqual(len(message['actions']), 3)

    def test_excess_notices_are_retired(self):
        for _ in range(32):
            self.post()
        self.assertEqual(len(self.service.rows), 24)
        self.assertEqual(self.signals[-1][-1], 4)
        with self.assertRaises(ValueError):
            self.post()


if __name__ == '__main__':
    unittest.main()
