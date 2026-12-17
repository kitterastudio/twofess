-- Хосын зөвлөмжийн англи хувилбар (2026-12-18). tf_tips.topic_en, t_en, b_en, n-ээр. Багана db/twofess.sql-д.
begin;
alter table tf_tips add column if not exists topic_en text;
alter table tf_tips add column if not exists t_en text;
alter table tf_tips add column if not exists b_en text;
update tf_tips t set topic_en = v.topic_en, t_en = v.t_en, b_en = v.b_en from (values
  (0, 'Talking', 'Notice the small bids', 'Your partner reaches for you many times a day: pointing out the window, starting a little story. When that happens, put your phone down and turn toward them. Happy couples rarely miss these small moments.'),
  (1, 'Talking', 'Listen before you advise', 'When your partner talks about a problem, it is tempting to jump in with a fix. First ask, "Do you want advice, or should I just listen?" Most of the time people simply want to be understood.'),
  (2, 'Talking', 'Say back what you heard', 'When your partner finishes, repeat what you heard in your own words. Misunderstandings get fixed on the spot, and your partner feels truly heard.'),
  (3, 'Talking', 'Ten minutes a day', 'Set aside ten phone-free minutes every day to talk about how your day went. Even better if you talk about something other than work and chores.'),
  (4, 'Talking', 'Ask open questions', 'Instead of "Did you have a good day?", ask "What was the most interesting part of your day?" Questions that can''t be answered with yes or no take the conversation deeper.'),
  (5, 'Talking', 'Put the phone away', 'Even a phone lying on the table makes a conversation shallower. When you eat or talk together, leave it in another room or in your bag.'),
  (6, 'Conflict', 'Start gently', 'How an argument ends depends a lot on its first three minutes. Instead of "You always…", start with how you feel and say what you need.'),
  (7, 'Conflict', 'A request, not criticism', 'Talk about one action, not who they are. Instead of "You''re careless", say "When you don''t come when you said, I worry."'),
  (8, 'Conflict', 'Take a break', 'If an argument gets too heated, agree to "take twenty minutes and talk again." Nobody thinks clearly with a racing heart. Come back and finish the conversation.'),
  (9, 'Conflict', 'Accept the repair attempt', 'In the middle of an argument, a joke, a hand reached out or "I shouldn''t have said that" is an attempt to make up. Accepting it matters far more than winning.'),
  (10, 'Conflict', 'Remember you''re one team', 'In an argument, remember you''re on the same team, not who is right. Asking "How do we solve this together?" changes the tone of the conversation.'),
  (11, 'Conflict', 'One topic at a time', 'Stick to one topic per argument. Every old complaint you add makes the problem bigger and the solution further away.'),
  (12, 'Gratitude', 'Five positives for every negative', 'Happy couples show five positive moments for every negative one. Praise, thanks, a smile and a touch all count.'),
  (13, 'Gratitude', 'Be glad for small things', 'Say "Thank you" for everyday small things: making tea, sending a message, waiting for you. Knowing their efforts are noticed brings people closer.'),
  (14, 'Gratitude', 'Praise them in front of others', 'Talk about your partner''s best qualities in front of friends and family. Praise heard in public means even more than praise heard alone.'),
  (15, 'Gratitude', 'Say what it''s for', '"Thank you for really listening to me today" is stronger than "You''re great". Name what you''re grateful for.'),
  (16, 'Gratitude', 'In their love language', 'Everyone feels love differently: through words, through time together, through help. Look at your love language test results and say thanks in your partner''s language.'),
  (17, 'Time together', 'A date every week', 'Plan time just for the two of you at least once a week. It doesn''t have to be expensive: a walk together or cooking at home is a date too.'),
  (18, 'Time together', 'Try something new together', 'Couples who try new things together feel closer. A new place, a new dish or a new hobby brings back the excitement of when you first met.'),
  (19, 'Time together', 'Morning and evening hellos', 'When you part in the morning and meet again at night, hug for a few seconds and look each other in the eye. This small habit at the start and end of the day keeps a relationship steady.'),
  (20, 'Time together', 'Rituals that are only yours', 'Create rituals only the two of you share, like Sunday morning tea or a movie night at the start of every month. A repeated good moment becomes something you both look forward to.'),
  (21, 'Time together', 'Respect time alone', 'Even people in love need time alone. When your partner wants some time for themselves, don''t take it as them pulling away from you.'),
  (22, 'Closeness', 'Touch every day', 'Small touches like holding hands or an arm around the shoulders calm us and bring us closer. A hug longer than twenty seconds lowers stress.'),
  (23, 'Closeness', 'Look them in the eye', 'When you talk, look into your partner''s eyes, not at a phone or a screen. Even a few minutes of eye contact adds to the feeling of closeness.'),
  (24, 'Closeness', 'Say what you want', 'Don''t expect your partner to read your mind. Simply saying what you want and what you love is far better than letting resentment build up.'),
  (25, 'Closeness', 'Know your partner''s world', 'Knowing your partner''s friends, worries and dreams is the foundation of closeness. Ask what matters most to them this week.'),
  (26, 'Long distance', 'Set a regular time', 'Agree to talk at a set time every day or every week. Looking forward to that time makes the distance easier to forget.'),
  (27, 'Long distance', 'Share your day', 'It''s the small things, not big news, that bring you closest: your lunch, something you saw on the way, a song you heard. Send them as photos or voice messages.'),
  (28, 'Long distance', 'Plan your next visit', 'Knowing when you''ll see each other makes time apart easier. Agree on the date and note it in the Together section.'),
  (29, 'Long distance', 'Find things to do together', 'Watch the same movie at the same time, play an online game or read the same book, even when you''re far apart. Shared experiences bring you closer than talking.')
) as v(n, topic_en, t_en, b_en) where t.n = v.n;
commit;
