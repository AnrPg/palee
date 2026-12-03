defmodule Palee.Journal.Domain.ThemeTemplates do
  @moduledoc """
  ADR-1000: ready weekly themes the Palee team picks from (ANR 2026-12-03:
  «templates and concrete ones»). Picking one fills the platform form;
  nothing is published until the team saves a week.

    * A theme has a stable `id` (a slug, never reused), a `group` and a
      `title` (≤ 80 characters) and `prompt` (≤ 280) in every app locale.
    * An athlete-of-the-week story (≤ 400) has one `{feat}` to fill in with
      what the athlete did, e.g. «10 pull-ups» or «το πρώτο της muscle-up».
      The athlete's name is shown next to the story, so a story never names
      them.

  Groups: `progress` (personal progress), `wod` (workouts and moves),
  `community` (the people around you), `recovery` (rest), `mindset`
  (motivation and goals) and `season` (a time of year).

  Wording is gender-neutral wherever the language allows (ANR's members are
  every gender): no «φρέσκο», «ο πρώτος», «κάνε του tag». Texts never ask for
  something the app cannot do (there is no @mention / tagging of accounts).
  """

  @locales ~w(en el ar ru de es pt-PT he it bg nl fr)

  @groups ~w(progress wod community recovery mindset season)

  @templates [
    %{
      id: "before-after",
      group: "progress",
      title: %{
        "en" => "Before and after",
        "el" => "Πριν και μετά",
        "ar" => "قبل وبعد",
        "ru" => "До и после",
        "de" => "Vorher und nachher",
        "es" => "Antes y después",
        "pt-PT" => "Antes e depois",
        "he" => "לפני ואחרי",
        "it" => "Prima e dopo",
        "bg" => "Преди и след",
        "nl" => "Voor en na",
        "fr" => "Avant et après"
      },
      prompt: %{
        "en" => "Where were you when you started, and where are you now?",
        "el" => "Πού ήσουν όταν ξεκίνησες και πού είσαι τώρα;",
        "ar" => "أين كنت عندما بدأت، وأين أنت الآن؟",
        "ru" => "Каким был твой старт и где ты сейчас?",
        "de" => "Wo standest du am Anfang, und wo stehst du heute?",
        "es" => "¿Dónde estabas cuando empezaste y dónde estás ahora?",
        "pt-PT" => "Onde estavas quando começaste e onde estás agora?",
        "he" => "איפה היית כשהתחלת, ואיפה אתה היום?",
        "it" => "Dov'eri quando hai iniziato e dove sei adesso?",
        "bg" => "Къде беше, когато започна, и къде си сега?",
        "nl" => "Waar stond je toen je begon, en waar sta je nu?",
        "fr" => "Où en étais-tu à tes débuts, et où en es-tu aujourd'hui ?"
      }
    },
    %{
      id: "small-pr",
      group: "progress",
      title: %{
        "en" => "A small PR",
        "el" => "Ένα μικρό PR",
        "ar" => "رقم شخصي صغير",
        "ru" => "Маленький PR",
        "de" => "Ein kleiner PR",
        "es" => "Un pequeño PR",
        "pt-PT" => "Um pequeno PR",
        "he" => "PR קטן",
        "it" => "Un piccolo PR",
        "bg" => "Малък PR",
        "nl" => "Een kleine PR",
        "fr" => "Un petit PR"
      },
      prompt: %{
        "en" =>
          "It doesn't have to be a lifetime best. What did you do a little better this week?",
        "el" => "Δεν χρειάζεται να είναι ρεκόρ ζωής. Τι έκανες λίγο καλύτερα αυτή την εβδομάδα;",
        "ar" => "لا يجب أن يكون أفضل رقم في حياتك. ما الذي أديته أفضل قليلًا هذا الأسبوع؟",
        "ru" =>
          "Не обязательно рекорд всей жизни. Что у тебя получилось чуть лучше на этой неделе?",
        "de" =>
          "Es muss keine Lebensbestleistung sein. Was hast du diese Woche ein bisschen besser gemacht?",
        "es" =>
          "No tiene que ser tu mejor marca de siempre. ¿Qué hiciste un poco mejor esta semana?",
        "pt-PT" =>
          "Não tem de ser o recorde da tua vida. O que fizeste um pouco melhor esta semana?",
        "he" => "זה לא חייב להיות שיא של כל הזמנים. מה עשית קצת יותר טוב השבוע?",
        "it" =>
          "Non deve essere il record della vita. Cosa hai fatto un po' meglio questa settimana?",
        "bg" => "Не е нужно да е рекорд за цял живот. Какво направи малко по-добре тази седмица?",
        "nl" =>
          "Het hoeft geen record aller tijden te zijn. Wat deed je deze week net iets beter?",
        "fr" =>
          "Pas besoin d'un record de toute une vie. Qu'as-tu fait un peu mieux cette semaine ?"
      }
    },
    %{
      id: "your-first",
      group: "progress",
      title: %{
        "en" => "Your first",
        "el" => "Το πρώτο σου",
        "ar" => "إنجازك الأول",
        "ru" => "Твоё первое",
        "de" => "Deine Premiere",
        "es" => "Tu primer logro",
        "pt-PT" => "A tua estreia",
        "he" => "הראשון שלך",
        "it" => "Il tuo primo traguardo",
        "bg" => "Твоето първо",
        "nl" => "Jouw eerste mijlpaal",
        "fr" => "Ta grande première"
      },
      prompt: %{
        "en" => "First pull-up, first double under, first day at the box. Tell us the story.",
        "el" => "Πρώτο pull-up, πρώτο double under, πρώτη μέρα στο box. Πες μας την ιστορία.",
        "ar" => "أول pull-up، أول double under، أول يوم في النادي. احكِ لنا القصة.",
        "ru" => "Первый pull-up, первый double under, первый день в зале. Расскажи историю.",
        "de" =>
          "Erster Pull-up, erster Double Under, erster Tag in der Box. Erzähl uns die Geschichte.",
        "es" =>
          "Primer pull-up, primer double under, primer día en el box. Cuéntanos la historia.",
        "pt-PT" =>
          "Primeiro pull-up, primeiro double under, primeiro dia na box. Conta-nos a história.",
        "he" => "פול-אפ ראשון, דאבל אנדר ראשון, יום ראשון בבוקס. ספר לנו את הסיפור.",
        "it" => "Primo pull-up, primo double under, primo giorno nel box. Raccontaci la storia.",
        "bg" => "Първо набиране, първи double under, първи ден в залата. Разкажи ни историята.",
        "nl" =>
          "Eerste pull-up, eerste double under, eerste dag in de box. Vertel ons het verhaal.",
        "fr" =>
          "Première traction, premier double under, premier jour à la box. Raconte-nous l'histoire."
      }
    },
    %{
      id: "hardest-wod",
      group: "wod",
      title: %{
        "en" => "Your hardest WOD",
        "el" => "Το πιο δύσκολο WOD σου",
        "ar" => "أصعب WOD لك",
        "ru" => "Твой самый тяжёлый WOD",
        "de" => "Dein härtestes WOD",
        "es" => "Tu WOD más duro",
        "pt-PT" => "O teu WOD mais duro",
        "he" => "ה-WOD הכי קשה שלך",
        "it" => "Il tuo WOD più duro",
        "bg" => "Най-трудният ти WOD",
        "nl" => "Je zwaarste WOD",
        "fr" => "Ton WOD le plus dur"
      },
      prompt: %{
        "en" => "Which one was it, and what got you through it?",
        "el" => "Ποιο ήταν και τι σε βοήθησε να το τελειώσεις;",
        "ar" => "ما هو، وما الذي ساعدك على إنهائه؟",
        "ru" => "Какой это был и что помогло тебе его закончить?",
        "de" => "Welches war es, und was hat dich durchgebracht?",
        "es" => "¿Cuál fue y qué te ayudó a terminarlo?",
        "pt-PT" => "Qual foi e o que te ajudou a terminá-lo?",
        "he" => "איזה זה היה, ומה עזר לך לסיים אותו?",
        "it" => "Qual era e cosa ti ha aiutato a finirlo?",
        "bg" => "Кой беше и какво ти помогна да го завършиш?",
        "nl" => "Welke was het, en wat hielp je om hem af te maken?",
        "fr" => "Lequel était-ce, et qu'est-ce qui t'a permis de le finir ?"
      }
    },
    %{
      id: "favourite-wod",
      group: "wod",
      title: %{
        "en" => "Your favourite WOD",
        "el" => "Το αγαπημένο σου WOD",
        "ar" => "الـ WOD المفضل لديك",
        "ru" => "Твой любимый WOD",
        "de" => "Dein Lieblings-WOD",
        "es" => "Tu WOD favorito",
        "pt-PT" => "O teu WOD preferido",
        "he" => "ה-WOD האהוב עליך",
        "it" => "Il tuo WOD preferito",
        "bg" => "Любимият ти WOD",
        "nl" => "Je favoriete WOD",
        "fr" => "Ton WOD préféré"
      },
      prompt: %{
        "en" => "Which WOD would you do again and again, and why?",
        "el" => "Ποιο WOD θα έκανες ξανά και ξανά, και γιατί;",
        "ar" => "أي WOD ستكرره مرة بعد مرة، ولماذا؟",
        "ru" => "Какой WOD хочется повторять снова и снова и почему?",
        "de" => "Welches WOD würdest du immer wieder machen, und warum?",
        "es" => "¿Qué WOD harías una y otra vez, y por qué?",
        "pt-PT" => "Que WOD farias vezes sem conta, e porquê?",
        "he" => "איזה WOD היית עושה שוב ושוב, ולמה?",
        "it" => "Quale WOD rifaresti all'infinito, e perché?",
        "bg" => "Кой WOD ти се иска да повтаряш отново и отново и защо?",
        "nl" => "Welke WOD zou je keer op keer doen, en waarom?",
        "fr" => "Quel WOD referais-tu encore et encore, et pourquoi ?"
      }
    },
    %{
      id: "move-you-avoid",
      group: "wod",
      title: %{
        "en" => "The move you avoid",
        "el" => "Η κίνηση που αποφεύγεις",
        "ar" => "الحركة التي تتجنبها",
        "ru" => "Движение, которого ты избегаешь",
        "de" => "Die Übung, die du meidest",
        "es" => "El movimiento que evitas",
        "pt-PT" => "O movimento que evitas",
        "he" => "התרגיל שאתה מתחמק ממנו",
        "it" => "Il movimento che eviti",
        "bg" => "Движението, което избягваш",
        "nl" => "De beweging die je ontwijkt",
        "fr" => "Le mouvement que tu évites"
      },
      prompt: %{
        "en" =>
          "Burpees, wall balls, thrusters? Which move do you avoid, and how are you working on it?",
        "el" => "Burpees, wall balls, thrusters; Ποια κίνηση αποφεύγεις και πώς τη δουλεύεις;",
        "ar" => "Burpees أو wall balls أو thrusters؟ أي حركة تتجنبها، وكيف تعمل عليها؟",
        "ru" =>
          "Burpees, wall balls, thrusters? Какое движение ты обходишь стороной и как над ним работаешь?",
        "de" =>
          "Burpees, Wall Balls, Thrusters? Welche Übung meidest du, und wie arbeitest du daran?",
        "es" =>
          "¿Burpees, wall balls, thrusters? ¿Qué movimiento evitas y cómo lo estás trabajando?",
        "pt-PT" =>
          "Burpees, wall balls, thrusters? Que movimento evitas e como o estás a trabalhar?",
        "he" => "ברפיז, וול בולס, תראסטרים? מאיזה תרגיל אתה מתחמק, ואיך אתה עובד עליו?",
        "it" => "Burpees, wall ball, thruster? Quale movimento eviti e come ci stai lavorando?",
        "bg" => "Burpees, wall balls, thrusters? Кое движение избягваш и как работиш по него?",
        "nl" =>
          "Burpees, wall balls, thrusters? Welke beweging ontwijk je, en hoe werk je eraan?",
        "fr" =>
          "Burpees, wall balls, thrusters ? Quel mouvement évites-tu, et comment le travailles-tu ?"
      }
    },
    %{
      id: "training-crew",
      group: "community",
      title: %{
        "en" => "Your training crew",
        "el" => "Η παρέα της προπόνησης",
        "ar" => "رفاق التمرين",
        "ru" => "Твоя команда",
        "de" => "Deine Trainingscrew",
        "es" => "Tu equipo de entreno",
        "pt-PT" => "A tua equipa de treino",
        "he" => "החבר'ה של האימון",
        "it" => "La tua squadra di allenamento",
        "bg" => "Твоята тренировъчна компания",
        "nl" => "Je trainingsmaatjes",
        "fr" => "Ta team d'entraînement"
      },
      prompt: %{
        "en" => "Who keeps you going? Say their name here and thank them.",
        "el" =>
          "Ποιος ή ποια σε σπρώχνει να συνεχίσεις; Γράψε το όνομα εδώ και πες ένα ευχαριστώ.",
        "ar" => "من يدفعك للاستمرار؟ اكتب اسمه هنا وقل شكرًا.",
        "ru" => "Кто не даёт тебе сдаться? Напиши здесь имя и скажи спасибо.",
        "de" => "Wer hält dich am Laufen? Schreib den Namen hier und sag danke.",
        "es" => "¿Quién te empuja a seguir? Escribe aquí su nombre y dale las gracias.",
        "pt-PT" => "Quem te faz continuar? Escreve aqui o nome e agradece.",
        "he" => "מי דוחף אותך להמשיך? כתוב כאן את השם ותגיד תודה.",
        "it" => "Chi ti spinge ad andare avanti? Scrivi qui il nome e di' grazie.",
        "bg" => "Кой те кара да продължаваш? Напиши името тук и кажи благодаря.",
        "nl" => "Wie houdt je gaande? Schrijf hier de naam en zeg bedankt.",
        "fr" => "Qui te pousse à continuer ? Écris son nom ici et dis merci."
      }
    },
    %{
      id: "coach-who-changed-you",
      group: "community",
      title: %{
        "en" => "The coach who changed you",
        "el" => "Ο coach που σε άλλαξε",
        "ar" => "المدرب الذي غيّرك",
        "ru" => "Тренер, который тебя изменил",
        "de" => "Der Coach, der dich verändert hat",
        "es" => "El coach que te cambió",
        "pt-PT" => "O coach que te mudou",
        "he" => "המאמן ששינה אותך",
        "it" => "Il coach che ha fatto la differenza",
        "bg" => "Треньорът, който те промени",
        "nl" => "De coach die je veranderde",
        "fr" => "Le coach qui a tout changé"
      },
      prompt: %{
        "en" => "One piece of advice you never forgot. What was it, and who gave it to you?",
        "el" => "Μια συμβουλή που δεν ξέχασες ποτέ. Ποια ήταν και ποιος ή ποια σου την είπε;",
        "ar" => "نصيحة لم تنسها أبدًا. ما هي، ومن قالها لك؟",
        "ru" => "Совет, который запомнился навсегда. Какой он и кто его дал?",
        "de" => "Ein Rat, den du nie vergessen hast. Wie lautete er, und von wem kam er?",
        "es" => "Un consejo que nunca olvidaste. ¿Cuál fue y quién te lo dio?",
        "pt-PT" => "Um conselho de que nunca te esqueceste. Qual foi e quem to deu?",
        "he" => "עצה אחת שלא שכחת אף פעם. מה היא הייתה, ומי נתן לך אותה?",
        "it" => "Un consiglio che non hai mai dimenticato. Qual era e chi te l'ha dato?",
        "bg" => "Съвет, който никога не забрави. Какъв беше и кой ти го даде?",
        "nl" => "Eén advies dat je nooit vergat. Wat was het, en van wie kwam het?",
        "fr" => "Un conseil que tu n'as jamais oublié. Lequel, et qui te l'a donné ?"
      }
    },
    %{
      id: "box-in-one-photo",
      group: "community",
      title: %{
        "en" => "Your box in one photo",
        "el" => "Το box σου σε μία φωτογραφία",
        "ar" => "ناديك في صورة واحدة",
        "ru" => "Твой зал на одном фото",
        "de" => "Deine Box in einem Foto",
        "es" => "Tu box en una foto",
        "pt-PT" => "A tua box numa foto",
        "he" => "הבוקס שלך בתמונה אחת",
        "it" => "Il tuo box in una foto",
        "bg" => "Твоята зала в една снимка",
        "nl" => "Je box in één foto",
        "fr" => "Ta box en une photo"
      },
      prompt: %{
        "en" => "Share one photo that says what your box means to you.",
        "el" => "Ανέβασε μια φωτογραφία που λέει τι σημαίνει για σένα το box σου.",
        "ar" => "شارك صورة واحدة تقول ماذا يعني لك ناديك.",
        "ru" => "Поделись фото, которое показывает, что для тебя значит твой зал.",
        "de" => "Teile ein Foto, das zeigt, was deine Box dir bedeutet.",
        "es" => "Comparte una foto que diga lo que tu box significa para ti.",
        "pt-PT" => "Partilha uma foto que diga o que a tua box significa para ti.",
        "he" => "שתף תמונה אחת שאומרת מה הבוקס שלך אומר לך.",
        "it" => "Condividi una foto che racconti cosa significa per te il tuo box.",
        "bg" => "Сподели снимка, която казва какво означава залата ти за теб.",
        "nl" => "Deel één foto die laat zien wat je box voor je betekent.",
        "fr" => "Partage une photo qui dit ce que ta box représente pour toi."
      }
    },
    %{
      id: "welcome-someone",
      group: "community",
      title: %{
        "en" => "Welcome someone",
        "el" => "Καλωσόρισε κάποιον",
        "ar" => "رحّب بعضو جديد",
        "ru" => "Поприветствуй новичка",
        "de" => "Heiß jemanden willkommen",
        "es" => "Da la bienvenida",
        "pt-PT" => "Dá as boas-vindas",
        "he" => "ברוכים הבאים",
        "it" => "Dai il benvenuto",
        "bg" => "Посрещни новите",
        "nl" => "Heet iemand welkom",
        "fr" => "Souhaite la bienvenue"
      },
      prompt: %{
        "en" => "New member at your box? Write what you wish you'd heard on your first day.",
        "el" =>
          "Νέο μέλος στο box σου; Γράψε εδώ αυτό που θα ήθελες να ακούσεις την πρώτη σου μέρα.",
        "ar" => "عضو جديد في ناديك؟ اكتب ما كنت تتمنى سماعه في يومك الأول.",
        "ru" => "В зале новенькие? Напиши то, что хотелось бы услышать в свой первый день.",
        "de" =>
          "Neues Mitglied in deiner Box? Schreib, was du an deinem ersten Tag gern gehört hättest.",
        "es" =>
          "¿Hay alguien nuevo en tu box? Escribe lo que te habría gustado oír tu primer día.",
        "pt-PT" =>
          "Há alguém novo na tua box? Escreve o que gostavas de ter ouvido no teu primeiro dia.",
        "he" => "יש חבר חדש בבוקס? כתוב מה היית רוצה לשמוע ביום הראשון שלך.",
        "it" =>
          "C'è qualcuno di nuovo nel tuo box? Scrivi cosa avresti voluto sentirti dire il primo giorno.",
        "bg" =>
          "Има ли нов човек в залата ти? Напиши какво ти се е искало да чуеш в първия си ден.",
        "nl" => "Nieuw lid in je box? Schrijf wat je op je eerste dag graag had gehoord.",
        "fr" =>
          "Quelqu'un de nouveau dans ta box ? Écris ce que tu aurais aimé entendre le premier jour."
      }
    },
    %{
      id: "recovery",
      group: "recovery",
      title: %{
        "en" => "Recovery",
        "el" => "Η ανάκαμψη",
        "ar" => "التعافي",
        "ru" => "Восстановление",
        "de" => "Regeneration",
        "es" => "Recuperación",
        "pt-PT" => "Recuperação",
        "he" => "התאוששות",
        "it" => "Recupero",
        "bg" => "Възстановяване",
        "nl" => "Herstel",
        "fr" => "Récupération"
      },
      prompt: %{
        "en" => "Sleep, food, stretching. What helps you recover before the next session?",
        "el" =>
          "Ύπνος, φαγητό, stretching. Τι σε βοηθά να ξεκουράζεσαι σωστά πριν την επόμενη προπόνηση;",
        "ar" => "النوم، الطعام، الإطالة. ما الذي يساعدك على التعافي قبل التمرين التالي؟",
        "ru" =>
          "Сон, еда, растяжка. Что помогает тебе восстановиться перед следующей тренировкой?",
        "de" =>
          "Schlaf, Essen, Stretching. Was hilft dir, dich vor dem nächsten Training zu erholen?",
        "es" =>
          "Sueño, comida, estiramientos. ¿Qué te ayuda a recuperarte antes del siguiente entreno?",
        "pt-PT" =>
          "Sono, comida, alongamentos. O que te ajuda a recuperar antes do próximo treino?",
        "he" => "שינה, אוכל, מתיחות. מה עוזר לך להתאושש לפני האימון הבא?",
        "it" =>
          "Sonno, cibo, stretching. Cosa ti aiuta a recuperare prima del prossimo allenamento?",
        "bg" =>
          "Сън, храна, разтягане. Какво ти помага да се възстановиш преди следващата тренировка?",
        "nl" => "Slaap, eten, stretchen. Wat helpt jou herstellen voor de volgende training?",
        "fr" =>
          "Sommeil, alimentation, étirements. Qu'est-ce qui t'aide à récupérer avant la prochaine séance ?"
      }
    },
    %{
      id: "rest-day",
      group: "recovery",
      title: %{
        "en" => "Rest day",
        "el" => "Η μέρα ξεκούρασης",
        "ar" => "يوم الراحة",
        "ru" => "День отдыха",
        "de" => "Ruhetag",
        "es" => "Día de descanso",
        "pt-PT" => "Dia de descanso",
        "he" => "יום מנוחה",
        "it" => "Giorno di riposo",
        "bg" => "Ден за почивка",
        "nl" => "Rustdag",
        "fr" => "Jour de repos"
      },
      prompt: %{
        "en" => "What do you do on rest days? A walk, mobility or the sofa?",
        "el" => "Τι κάνεις τις μέρες χωρίς προπόνηση; Περπάτημα, mobility ή καναπές;",
        "ar" => "ماذا تفعل في أيام الراحة؟ مشي، mobility أم الأريكة؟",
        "ru" => "Что ты делаешь в дни без тренировок? Прогулка, мобильность или диван?",
        "de" => "Was machst du an trainingsfreien Tagen? Spaziergang, Mobility oder Sofa?",
        "es" => "¿Qué haces los días sin entreno? ¿Paseo, movilidad o sofá?",
        "pt-PT" => "O que fazes nos dias sem treino? Caminhada, mobilidade ou sofá?",
        "he" => "מה אתה עושה בימים בלי אימון? הליכה, מוביליטי או ספה?",
        "it" => "Cosa fai nei giorni senza allenamento? Passeggiata, mobilità o divano?",
        "bg" => "Какво правиш в дните без тренировка? Разходка, мобилност или диван?",
        "nl" => "Wat doe je op dagen zonder training? Wandelen, mobility of de bank?",
        "fr" => "Que fais-tu les jours sans entraînement ? Marche, mobilité ou canapé ?"
      }
    },
    %{
      id: "next-goal",
      group: "mindset",
      title: %{
        "en" => "Your next goal",
        "el" => "Ο επόμενος στόχος",
        "ar" => "هدفك التالي",
        "ru" => "Твоя следующая цель",
        "de" => "Dein nächstes Ziel",
        "es" => "Tu próximo objetivo",
        "pt-PT" => "O teu próximo objetivo",
        "he" => "המטרה הבאה שלך",
        "it" => "Il tuo prossimo obiettivo",
        "bg" => "Следващата ти цел",
        "nl" => "Je volgende doel",
        "fr" => "Ton prochain objectif"
      },
      prompt: %{
        "en" => "Write your goal here. In a month, read it again and see how close you got.",
        "el" =>
          "Γράψε τον στόχο σου εδώ. Σε έναν μήνα ξαναδιάβασέ τον και δες πόσο κοντά έφτασες.",
        "ar" => "اكتب هدفك هنا. بعد شهر، اقرأه مجددًا وانظر كم اقتربت منه.",
        "ru" => "Запиши здесь свою цель. Через месяц перечитай её и оцени, что изменилось.",
        "de" =>
          "Schreib dein Ziel hier auf. Lies es in einem Monat noch einmal und schau, wie nah du dran bist.",
        "es" =>
          "Escribe aquí tu objetivo. Dentro de un mes, reléelo y mira cuánto te has acercado.",
        "pt-PT" =>
          "Escreve aqui o teu objetivo. Daqui a um mês, relê-o e vê o quanto te aproximaste.",
        "he" => "כתוב כאן את המטרה שלך. בעוד חודש, קרא אותה שוב ותראה כמה התקרבת.",
        "it" =>
          "Scrivi qui il tuo obiettivo. Tra un mese rileggilo e guarda quanta strada hai fatto.",
        "bg" => "Напиши целта си тук. След месец я прочети отново и виж докъде стигна.",
        "nl" =>
          "Schrijf je doel hier op. Lees het over een maand terug en kijk hoe dichtbij je bent.",
        "fr" => "Écris ton objectif ici. Dans un mois, relis-le et regarde le chemin parcouru."
      }
    },
    %{
      id: "day-you-wanted-to-quit",
      group: "mindset",
      title: %{
        "en" => "The day you wanted to quit",
        "el" => "Η μέρα που ήθελες να τα παρατήσεις",
        "ar" => "اليوم الذي أردت فيه الاستسلام",
        "ru" => "День, когда хотелось всё бросить",
        "de" => "Der Tag, an dem du aufhören wolltest",
        "es" => "El día que quisiste dejarlo",
        "pt-PT" => "O dia em que quiseste desistir",
        "he" => "היום שבו רצית לוותר",
        "it" => "Il giorno in cui volevi mollare",
        "bg" => "Денят, в който искаше да се откажеш",
        "nl" => "De dag dat je wilde stoppen",
        "fr" => "Le jour où tu as voulu tout arrêter"
      },
      prompt: %{
        "en" => "What made you stay? It might help someone who is there right now.",
        "el" => "Τι σε έκανε να μείνεις; Ίσως βοηθήσει κάποιον που είναι εκεί τώρα.",
        "ar" => "ما الذي جعلك تستمر؟ قد يساعد ذلك شخصًا يمر بهذا الآن.",
        "ru" => "Что заставило тебя остаться? Возможно, это поможет тому, кто сейчас там же.",
        "de" =>
          "Was hat dich bleiben lassen? Vielleicht hilft es jemandem, der gerade dort steht.",
        "es" => "¿Qué te hizo quedarte? Puede ayudar a alguien que está ahí ahora mismo.",
        "pt-PT" => "O que te fez ficar? Pode ajudar alguém que está nesse ponto agora.",
        "he" => "מה גרם לך להישאר? אולי זה יעזור למישהו שנמצא שם עכשיו.",
        "it" => "Cosa ti ha fatto restare? Potrebbe aiutare qualcuno che ci sta passando adesso.",
        "bg" => "Какво те накара да останеш? Може да помогне на някого, който е там сега.",
        "nl" => "Wat liet je blijven? Misschien helpt het iemand die daar nu zit.",
        "fr" =>
          "Qu'est-ce qui t'a fait rester ? Ça peut aider quelqu'un qui en est là en ce moment."
      }
    },
    %{
      id: "why-you-started",
      group: "mindset",
      title: %{
        "en" => "Why you started",
        "el" => "Γιατί ξεκίνησες",
        "ar" => "لماذا بدأت",
        "ru" => "С чего всё началось",
        "de" => "Warum du angefangen hast",
        "es" => "Por qué empezaste",
        "pt-PT" => "Porque começaste",
        "he" => "למה התחלת",
        "it" => "Perché hai iniziato",
        "bg" => "Защо започна",
        "nl" => "Waarom je begon",
        "fr" => "Pourquoi tu as commencé"
      },
      prompt: %{
        "en" => "Remember why you first walked into a box? Is it still true?",
        "el" => "Θυμάσαι τον λόγο που μπήκες πρώτη φορά σε box; Ισχύει ακόμα;",
        "ar" => "هل تتذكر لماذا دخلت النادي أول مرة؟ هل ما زال السبب نفسه؟",
        "ru" => "Помнишь, что впервые привело тебя в зал? Это всё ещё так?",
        "de" =>
          "Weißt du noch, warum du zum ersten Mal in eine Box gekommen bist? Gilt das noch?",
        "es" => "¿Recuerdas por qué entraste por primera vez en un box? ¿Sigue siendo así?",
        "pt-PT" => "Lembras-te de porque entraste numa box pela primeira vez? Ainda é assim?",
        "he" => "זוכר למה נכנסת לבוקס בפעם הראשונה? זה עדיין נכון?",
        "it" => "Ricordi cosa ti ha portato in un box la prima volta? È ancora così?",
        "bg" => "Помниш ли какво те доведе в залата за първи път? Още ли е така?",
        "nl" => "Weet je nog waarom je voor het eerst een box binnenliep? Klopt dat nog steeds?",
        "fr" =>
          "Tu te souviens de la raison de ta première venue à la box ? Est-ce toujours vrai ?"
      }
    },
    %{
      id: "summer",
      group: "season",
      title: %{
        "en" => "Summer at the box",
        "el" => "Καλοκαίρι στο box",
        "ar" => "الصيف في النادي",
        "ru" => "Лето в зале",
        "de" => "Sommer in der Box",
        "es" => "Verano en el box",
        "pt-PT" => "Verão na box",
        "he" => "קיץ בבוקס",
        "it" => "Estate nel box",
        "bg" => "Лято в залата",
        "nl" => "Zomer in de box",
        "fr" => "L'été à la box"
      },
      prompt: %{
        "en" => "Heat, sweat and WODs outside. How do you train in summer?",
        "el" => "Ζέστη, ιδρώτας και WOD έξω. Πώς προπονείσαι το καλοκαίρι;",
        "ar" => "حرّ وعرق وWOD في الخارج. كيف تتمرن في الصيف؟",
        "ru" => "Жара, пот и WOD на улице. Как ты тренируешься летом?",
        "de" => "Hitze, Schweiß und WODs draußen. Wie trainierst du im Sommer?",
        "es" => "Calor, sudor y WODs al aire libre. ¿Cómo entrenas en verano?",
        "pt-PT" => "Calor, suor e WODs ao ar livre. Como treinas no verão?",
        "he" => "חום, זיעה ו-WOD בחוץ. איך אתה מתאמן בקיץ?",
        "it" => "Caldo, sudore e WOD all'aperto. Come ti alleni d'estate?",
        "bg" => "Жега, пот и WOD навън. Как тренираш през лятото?",
        "nl" => "Hitte, zweet en WODs buiten. Hoe train jij in de zomer?",
        "fr" => "Chaleur, sueur et WODs dehors. Comment t'entraînes-tu l'été ?"
      }
    },
    %{
      id: "year-in-review",
      group: "season",
      title: %{
        "en" => "Your year in review",
        "el" => "Ο απολογισμός της χρονιάς",
        "ar" => "حصاد عامك",
        "ru" => "Итоги года",
        "de" => "Dein Jahresrückblick",
        "es" => "Tu año en resumen",
        "pt-PT" => "O teu ano em revista",
        "he" => "סיכום השנה שלך",
        "it" => "Il tuo anno in sintesi",
        "bg" => "Твоята година",
        "nl" => "Jouw jaaroverzicht",
        "fr" => "Ton bilan de l'année"
      },
      prompt: %{
        "en" => "Three things you achieved this year, and one you want next year.",
        "el" => "Τρία πράγματα που πέτυχες φέτος και ένα που θέλεις για την επόμενη χρονιά.",
        "ar" => "ثلاثة أشياء حققتها هذا العام، وشيء واحد تريده في العام القادم.",
        "ru" => "Три твоих достижения этого года и одна цель на следующий.",
        "de" =>
          "Drei Dinge, die du dieses Jahr geschafft hast, und eins, das du nächstes Jahr willst.",
        "es" => "Tres cosas que lograste este año y una que quieres para el próximo.",
        "pt-PT" => "Três coisas que conseguiste este ano e uma que queres para o próximo.",
        "he" => "שלושה דברים שהשגת השנה ואחד שאתה רוצה בשנה הבאה.",
        "it" => "Tre cose che hai ottenuto quest'anno e una che vuoi per il prossimo.",
        "bg" => "Три неща, които постигна тази година, и едно, което искаш за следващата.",
        "nl" => "Drie dingen die je dit jaar bereikte, en één die je volgend jaar wilt.",
        "fr" =>
          "Trois choses que tu as réussies cette année, et une que tu veux pour l'an prochain."
      }
    },
    %{
      id: "new-year-goal",
      group: "season",
      title: %{
        "en" => "New year, new goal",
        "el" => "Νέα χρονιά, νέος στόχος",
        "ar" => "عام جديد، هدف جديد",
        "ru" => "Новый год — новая цель",
        "de" => "Neues Jahr, neues Ziel",
        "es" => "Año nuevo, objetivo nuevo",
        "pt-PT" => "Ano novo, objetivo novo",
        "he" => "שנה חדשה, מטרה חדשה",
        "it" => "Anno nuovo, obiettivo nuovo",
        "bg" => "Нова година, нова цел",
        "nl" => "Nieuw jaar, nieuw doel",
        "fr" => "Nouvelle année, nouvel objectif"
      },
      prompt: %{
        "en" =>
          "Write your goal for the new year here. In a month, read it again and see how close you got.",
        "el" =>
          "Γράψε εδώ τον στόχο σου για τη νέα χρονιά. Σε έναν μήνα ξαναδιάβασέ τον και δες πόσο κοντά έφτασες.",
        "ar" => "اكتب هنا هدفك للعام الجديد. بعد شهر، اقرأه مجددًا وانظر كم اقتربت منه.",
        "ru" =>
          "Запиши здесь свою цель на новый год. Через месяц перечитай её и оцени, что изменилось.",
        "de" =>
          "Schreib hier dein Ziel für das neue Jahr auf. Lies es in einem Monat noch einmal und schau, wie nah du dran bist.",
        "es" =>
          "Escribe aquí tu objetivo para el nuevo año. Dentro de un mes, reléelo y mira cuánto te has acercado.",
        "pt-PT" =>
          "Escreve aqui o teu objetivo para o novo ano. Daqui a um mês, relê-o e vê o quanto te aproximaste.",
        "he" => "כתוב כאן את המטרה שלך לשנה החדשה. בעוד חודש, קרא אותה שוב ותראה כמה התקרבת.",
        "it" =>
          "Scrivi qui il tuo obiettivo per il nuovo anno. Tra un mese rileggilo e guarda quanta strada hai fatto.",
        "bg" =>
          "Напиши тук целта си за новата година. След месец я прочети отново и виж докъде стигна.",
        "nl" =>
          "Schrijf hier je doel voor het nieuwe jaar op. Lees het over een maand terug en kijk hoe dichtbij je bent.",
        "fr" =>
          "Écris ici ton objectif pour la nouvelle année. Dans un mois, relis-le et regarde le chemin parcouru."
      }
    }
  ]

  @athlete_stories [
    %{
      id: "journal-every-week",
      story: %{
        "en" => "From 0 to {feat}, with notes in the Journal every week.",
        "el" => "Από 0 σε {feat}, με σημειώσεις στο Journal κάθε εβδομάδα.",
        "ar" => "من الصفر إلى {feat}، مع ملاحظات في اليوميات كل أسبوع.",
        "ru" => "С нуля до {feat}, с записями в дневнике каждую неделю.",
        "de" => "Von 0 auf {feat}, mit Notizen im Tagebuch jede Woche.",
        "es" => "De 0 a {feat}, con notas en el diario cada semana.",
        "pt-PT" => "De 0 a {feat}, com notas no diário todas as semanas.",
        "he" => "מאפס ל-{feat}, עם רשימות ביומן כל שבוע.",
        "it" => "Da 0 a {feat}, con note nel diario ogni settimana.",
        "bg" => "От 0 до {feat}, с бележки в дневника всяка седмица.",
        "nl" => "Van 0 naar {feat}, met elke week notities in het logboek.",
        "fr" => "De 0 à {feat}, avec des notes dans le journal chaque semaine."
      }
    },
    %{
      id: "never-misses",
      story: %{
        "en" => "Never misses a session: {feat}, always with a smile.",
        "el" => "Δεν χάνει προπόνηση: {feat} και πάντα με χαμόγελο.",
        "ar" => "لا يفوّت أي تمرين: {feat}، ودائمًا بابتسامة.",
        "ru" => "Не пропускает ни одной тренировки: {feat}, и всегда с улыбкой.",
        "de" => "Verpasst kein Training: {feat}, immer mit einem Lächeln.",
        "es" => "No falta a ningún entreno: {feat}, siempre con una sonrisa.",
        "pt-PT" => "Não falha um treino: {feat}, sempre com um sorriso.",
        "he" => "לא מפספס אימון: {feat}, תמיד עם חיוך.",
        "it" => "Non salta un allenamento: {feat}, sempre col sorriso.",
        "bg" => "Не пропуска тренировка: {feat}, винаги с усмивка.",
        "nl" => "Mist geen enkele training: {feat}, altijd met een glimlach.",
        "fr" => "Ne manque aucune séance : {feat}, toujours avec le sourire."
      }
    },
    %{
      id: "there-for-new-members",
      story: %{
        "en" => "Always there for every new member. This week: {feat}.",
        "el" => "Πάντα εκεί για κάθε νέο μέλος. Αυτή την εβδομάδα: {feat}.",
        "ar" => "حاضر دائمًا لكل عضو جديد. هذا الأسبوع: {feat}.",
        "ru" => "Всегда рядом с каждым новичком. На этой неделе: {feat}.",
        "de" => "Immer da für jedes neue Mitglied. Diese Woche: {feat}.",
        "es" => "Siempre ahí para cada miembro nuevo. Esta semana: {feat}.",
        "pt-PT" => "Sempre presente para cada novo membro. Esta semana: {feat}.",
        "he" => "תמיד שם בשביל כל חבר חדש. השבוע: {feat}.",
        "it" => "Sempre presente per ogni nuovo membro. Questa settimana: {feat}.",
        "bg" => "Винаги до всеки нов член. Тази седмица: {feat}.",
        "nl" => "Altijd daar voor elk nieuw lid. Deze week: {feat}.",
        "fr" => "Toujours là pour chaque nouveau membre. Cette semaine : {feat}."
      }
    },
    %{
      id: "comeback",
      story: %{
        "en" => "Back after an injury, and now: {feat}.",
        "el" => "Επέστρεψε μετά από τραυματισμό και τώρα: {feat}.",
        "ar" => "عاد بعد إصابة، والآن: {feat}.",
        "ru" => "После травмы снова в строю, и теперь: {feat}.",
        "de" => "Nach einer Verletzung zurück, und jetzt: {feat}.",
        "es" => "Volvió tras una lesión y ahora: {feat}.",
        "pt-PT" => "Voltou depois de uma lesão e agora: {feat}.",
        "he" => "חזר אחרי פציעה, ועכשיו: {feat}.",
        "it" => "Dopo un infortunio è di nuovo in pista, e ora: {feat}.",
        "bg" => "Върна се след контузия и сега: {feat}.",
        "nl" => "Terug na een blessure, en nu: {feat}.",
        "fr" => "De retour après une blessure, et maintenant : {feat}."
      }
    },
    %{
      id: "first-year",
      story: %{
        "en" => "First year at the box, and already: {feat}.",
        "el" => "Πρώτη χρονιά στο box και ήδη: {feat}.",
        "ar" => "السنة الأولى في النادي، وبالفعل: {feat}.",
        "ru" => "Первый год в зале, и уже: {feat}.",
        "de" => "Das erste Jahr in der Box, und schon: {feat}.",
        "es" => "Primer año en el box y ya: {feat}.",
        "pt-PT" => "Primeiro ano na box e já: {feat}.",
        "he" => "שנה ראשונה בבוקס, וכבר: {feat}.",
        "it" => "Primo anno nel box e già: {feat}.",
        "bg" => "Първа година в залата и вече: {feat}.",
        "nl" => "Eerste jaar in de box, en nu al: {feat}.",
        "fr" => "Première année à la box, et déjà : {feat}."
      }
    }
  ]

  @doc "The locales every template is written in (the app's locales)."
  def locales, do: @locales

  @doc "The template groups, in the order the platform page shows them."
  def groups, do: @groups

  @doc "Every theme template, grouped in `groups/0` order."
  def list do
    order = @groups |> Enum.with_index() |> Map.new()
    Enum.sort_by(@templates, &Map.fetch!(order, &1.group))
  end

  @doc "The athlete-of-the-week story patterns, each with one `{feat}`."
  def athlete_stories, do: @athlete_stories
end
