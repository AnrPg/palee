defmodule Palee.Repo.Migrations.RefinePaleeWeeklyThemes do
  @moduledoc """
  ADR-1000: the eight weeks seeded by `20271203151000_journal_nudges`, in
  every app locale and with gender-neutral wording (ANR 2026-12-03:
  «ετοίμασε τα 8 θέματα»).

    * Only seeded rows change: a row the Palee team wrote or edited has a
      `created_by_id` and is never touched.
    * The week that holds 1 January gets «Ο απολογισμός της χρονιάς» and the
      week after it «Νέα χρονιά, νέος στόχος»; every other week takes the next
      theme of `@weeks`, in order.

  The texts are copied from `Palee.Journal.Domain.ThemeTemplates` on
  2026-12-03 and kept here, so the migration gives the same rows whatever
  the templates become later.
  """

  use Ecto.Migration

  @weeks [
    %{
      title: %{
        "ar" => "رقم شخصي صغير",
        "bg" => "Малък PR",
        "de" => "Ein kleiner PR",
        "el" => "Ένα μικρό PR",
        "en" => "A small PR",
        "es" => "Un pequeño PR",
        "fr" => "Un petit PR",
        "he" => "PR קטן",
        "it" => "Un piccolo PR",
        "nl" => "Een kleine PR",
        "pt-PT" => "Um pequeno PR",
        "ru" => "Маленький PR"
      },
      prompt: %{
        "ar" => "لا يجب أن يكون أفضل رقم في حياتك. ما الذي أديته أفضل قليلًا هذا الأسبوع؟",
        "bg" => "Не е нужно да е рекорд за цял живот. Какво направи малко по-добре тази седмица?",
        "de" =>
          "Es muss keine Lebensbestleistung sein. Was hast du diese Woche ein bisschen besser gemacht?",
        "el" => "Δεν χρειάζεται να είναι ρεκόρ ζωής. Τι έκανες λίγο καλύτερα αυτή την εβδομάδα;",
        "en" =>
          "It doesn't have to be a lifetime best. What did you do a little better this week?",
        "es" =>
          "No tiene que ser tu mejor marca de siempre. ¿Qué hiciste un poco mejor esta semana?",
        "fr" =>
          "Pas besoin d'un record de toute une vie. Qu'as-tu fait un peu mieux cette semaine ?",
        "he" => "זה לא חייב להיות שיא של כל הזמנים. מה עשית קצת יותר טוב השבוע?",
        "it" =>
          "Non deve essere il record della vita. Cosa hai fatto un po' meglio questa settimana?",
        "nl" =>
          "Het hoeft geen record aller tijden te zijn. Wat deed je deze week net iets beter?",
        "pt-PT" =>
          "Não tem de ser o recorde da tua vida. O que fizeste um pouco melhor esta semana?",
        "ru" =>
          "Не обязательно рекорд всей жизни. Что у тебя получилось чуть лучше на этой неделе?"
      }
    },
    %{
      title: %{
        "ar" => "أصعب WOD لك",
        "bg" => "Най-трудният ти WOD",
        "de" => "Dein härtestes WOD",
        "el" => "Το πιο δύσκολο WOD σου",
        "en" => "Your hardest WOD",
        "es" => "Tu WOD más duro",
        "fr" => "Ton WOD le plus dur",
        "he" => "ה-WOD הכי קשה שלך",
        "it" => "Il tuo WOD più duro",
        "nl" => "Je zwaarste WOD",
        "pt-PT" => "O teu WOD mais duro",
        "ru" => "Твой самый тяжёлый WOD"
      },
      prompt: %{
        "ar" => "ما هو، وما الذي ساعدك على إنهائه؟",
        "bg" => "Кой беше и какво ти помогна да го завършиш?",
        "de" => "Welches war es, und was hat dich durchgebracht?",
        "el" => "Ποιο ήταν και τι σε βοήθησε να το τελειώσεις;",
        "en" => "Which one was it, and what got you through it?",
        "es" => "¿Cuál fue y qué te ayudó a terminarlo?",
        "fr" => "Lequel était-ce, et qu'est-ce qui t'a permis de le finir ?",
        "he" => "איזה זה היה, ומה עזר לך לסיים אותו?",
        "it" => "Qual era e cosa ti ha aiutato a finirlo?",
        "nl" => "Welke was het, en wat hielp je om hem af te maken?",
        "pt-PT" => "Qual foi e o que te ajudou a terminá-lo?",
        "ru" => "Какой это был и что помогло тебе его закончить?"
      }
    },
    %{
      title: %{
        "ar" => "رفاق التمرين",
        "bg" => "Твоята тренировъчна компания",
        "de" => "Deine Trainingscrew",
        "el" => "Η παρέα της προπόνησης",
        "en" => "Your training crew",
        "es" => "Tu equipo de entreno",
        "fr" => "Ta team d'entraînement",
        "he" => "החבר'ה של האימון",
        "it" => "La tua squadra di allenamento",
        "nl" => "Je trainingsmaatjes",
        "pt-PT" => "A tua equipa de treino",
        "ru" => "Твоя команда"
      },
      prompt: %{
        "ar" => "من يدفعك للاستمرار؟ أشر إليه وقل شكرًا.",
        "bg" => "Кой те кара да продължаваш? Отбележи човека и кажи благодаря.",
        "de" => "Wer hält dich am Laufen? Markier die Person und sag danke.",
        "el" => "Ποιος ή ποια σε σπρώχνει να συνεχίσεις; Κάνε tag και πες ένα ευχαριστώ.",
        "en" => "Who keeps you going? Tag them and say thanks.",
        "es" => "¿Quién te empuja a seguir? Etiqueta a esa persona y dale las gracias.",
        "fr" => "Qui te pousse à continuer ? Identifie cette personne et dis-lui merci.",
        "he" => "מי דוחף אותך להמשיך? תייג ותגיד תודה.",
        "it" => "Chi ti spinge ad andare avanti? Tagga quella persona e dille grazie.",
        "nl" => "Wie houdt je gaande? Tag die persoon en zeg bedankt.",
        "pt-PT" => "Quem te faz continuar? Identifica essa pessoa e agradece-lhe.",
        "ru" => "Кто не даёт тебе сдаться? Отметь этого человека и скажи спасибо."
      }
    },
    %{
      title: %{
        "ar" => "إنجازك الأول",
        "bg" => "Твоето първо",
        "de" => "Deine Premiere",
        "el" => "Το πρώτο σου",
        "en" => "Your first",
        "es" => "Tu primer logro",
        "fr" => "Ta grande première",
        "he" => "הראשון שלך",
        "it" => "Il tuo primo traguardo",
        "nl" => "Jouw eerste mijlpaal",
        "pt-PT" => "A tua estreia",
        "ru" => "Твоё первое"
      },
      prompt: %{
        "ar" => "أول pull-up، أول double under، أول يوم في النادي. احكِ لنا القصة.",
        "bg" => "Първо набиране, първи double under, първи ден в залата. Разкажи ни историята.",
        "de" =>
          "Erster Pull-up, erster Double Under, erster Tag in der Box. Erzähl uns die Geschichte.",
        "el" => "Πρώτο pull-up, πρώτο double under, πρώτη μέρα στο box. Πες μας την ιστορία.",
        "en" => "First pull-up, first double under, first day at the box. Tell us the story.",
        "es" =>
          "Primer pull-up, primer double under, primer día en el box. Cuéntanos la historia.",
        "fr" =>
          "Première traction, premier double under, premier jour à la box. Raconte-nous l'histoire.",
        "he" => "פול-אפ ראשון, דאבל אנדר ראשון, יום ראשון בבוקס. ספר לנו את הסיפור.",
        "it" => "Primo pull-up, primo double under, primo giorno nel box. Raccontaci la storia.",
        "nl" =>
          "Eerste pull-up, eerste double under, eerste dag in de box. Vertel ons het verhaal.",
        "pt-PT" =>
          "Primeiro pull-up, primeiro double under, primeiro dia na box. Conta-nos a história.",
        "ru" => "Первый pull-up, первый double under, первый день в зале. Расскажи историю."
      }
    },
    %{
      title: %{
        "ar" => "التعافي",
        "bg" => "Възстановяване",
        "de" => "Regeneration",
        "el" => "Η ανάκαμψη",
        "en" => "Recovery",
        "es" => "Recuperación",
        "fr" => "Récupération",
        "he" => "התאוששות",
        "it" => "Recupero",
        "nl" => "Herstel",
        "pt-PT" => "Recuperação",
        "ru" => "Восстановление"
      },
      prompt: %{
        "ar" => "النوم، الطعام، الإطالة. ما الذي يساعدك على التعافي قبل التمرين التالي؟",
        "bg" =>
          "Сън, храна, разтягане. Какво ти помага да се възстановиш преди следващата тренировка?",
        "de" =>
          "Schlaf, Essen, Stretching. Was hilft dir, dich vor dem nächsten Training zu erholen?",
        "el" =>
          "Ύπνος, φαγητό, stretching. Τι σε βοηθά να ξεκουράζεσαι σωστά πριν την επόμενη προπόνηση;",
        "en" => "Sleep, food, stretching. What helps you recover before the next session?",
        "es" =>
          "Sueño, comida, estiramientos. ¿Qué te ayuda a recuperarte antes del siguiente entreno?",
        "fr" =>
          "Sommeil, alimentation, étirements. Qu'est-ce qui t'aide à récupérer avant la prochaine séance ?",
        "he" => "שינה, אוכל, מתיחות. מה עוזר לך להתאושש לפני האימון הבא?",
        "it" =>
          "Sonno, cibo, stretching. Cosa ti aiuta a recuperare prima del prossimo allenamento?",
        "nl" => "Slaap, eten, stretchen. Wat helpt jou herstellen voor de volgende training?",
        "pt-PT" =>
          "Sono, comida, alongamentos. O que te ajuda a recuperar antes do próximo treino?",
        "ru" =>
          "Сон, еда, растяжка. Что помогает тебе восстановиться перед следующей тренировкой?"
      }
    },
    %{
      title: %{
        "ar" => "الـ WOD المفضل لديك",
        "bg" => "Любимият ти WOD",
        "de" => "Dein Lieblings-WOD",
        "el" => "Το αγαπημένο σου WOD",
        "en" => "Your favourite WOD",
        "es" => "Tu WOD favorito",
        "fr" => "Ton WOD préféré",
        "he" => "ה-WOD האהוב עליך",
        "it" => "Il tuo WOD preferito",
        "nl" => "Je favoriete WOD",
        "pt-PT" => "O teu WOD preferido",
        "ru" => "Твой любимый WOD"
      },
      prompt: %{
        "ar" => "أي WOD ستكرره مرة بعد مرة، ولماذا؟",
        "bg" => "Кой WOD ти се иска да повтаряш отново и отново и защо?",
        "de" => "Welches WOD würdest du immer wieder machen, und warum?",
        "el" => "Ποιο WOD θα έκανες ξανά και ξανά, και γιατί;",
        "en" => "Which WOD would you do again and again, and why?",
        "es" => "¿Qué WOD harías una y otra vez, y por qué?",
        "fr" => "Quel WOD referais-tu encore et encore, et pourquoi ?",
        "he" => "איזה WOD היית עושה שוב ושוב, ולמה?",
        "it" => "Quale WOD rifaresti all'infinito, e perché?",
        "nl" => "Welke WOD zou je keer op keer doen, en waarom?",
        "pt-PT" => "Que WOD farias vezes sem conta, e porquê?",
        "ru" => "Какой WOD хочется повторять снова и снова и почему?"
      }
    },
    %{
      title: %{
        "ar" => "قبل وبعد",
        "bg" => "Преди и след",
        "de" => "Vorher und nachher",
        "el" => "Πριν και μετά",
        "en" => "Before and after",
        "es" => "Antes y después",
        "fr" => "Avant et après",
        "he" => "לפני ואחרי",
        "it" => "Prima e dopo",
        "nl" => "Voor en na",
        "pt-PT" => "Antes e depois",
        "ru" => "До и после"
      },
      prompt: %{
        "ar" => "أين كنت عندما بدأت، وأين أنت الآن؟",
        "bg" => "Къде беше, когато започна, и къде си сега?",
        "de" => "Wo standest du am Anfang, und wo stehst du heute?",
        "el" => "Πού ήσουν όταν ξεκίνησες και πού είσαι τώρα;",
        "en" => "Where were you when you started, and where are you now?",
        "es" => "¿Dónde estabas cuando empezaste y dónde estás ahora?",
        "fr" => "Où en étais-tu à tes débuts, et où en es-tu aujourd'hui ?",
        "he" => "איפה היית כשהתחלת, ואיפה אתה היום?",
        "it" => "Dov'eri quando hai iniziato e dove sei adesso?",
        "nl" => "Waar stond je toen je begon, en waar sta je nu?",
        "pt-PT" => "Onde estavas quando começaste e onde estás agora?",
        "ru" => "Каким был твой старт и где ты сейчас?"
      }
    },
    %{
      title: %{
        "ar" => "لماذا بدأت",
        "bg" => "Защо започна",
        "de" => "Warum du angefangen hast",
        "el" => "Γιατί ξεκίνησες",
        "en" => "Why you started",
        "es" => "Por qué empezaste",
        "fr" => "Pourquoi tu as commencé",
        "he" => "למה התחלת",
        "it" => "Perché hai iniziato",
        "nl" => "Waarom je begon",
        "pt-PT" => "Porque começaste",
        "ru" => "С чего всё началось"
      },
      prompt: %{
        "ar" => "هل تتذكر لماذا دخلت النادي أول مرة؟ هل ما زال السبب نفسه؟",
        "bg" => "Помниш ли какво те доведе в залата за първи път? Още ли е така?",
        "de" =>
          "Weißt du noch, warum du zum ersten Mal in eine Box gekommen bist? Gilt das noch?",
        "el" => "Θυμάσαι τον λόγο που μπήκες πρώτη φορά σε box; Ισχύει ακόμα;",
        "en" => "Remember why you first walked into a box? Is it still true?",
        "es" => "¿Recuerdas por qué entraste por primera vez en un box? ¿Sigue siendo así?",
        "fr" =>
          "Tu te souviens de la raison de ta première venue à la box ? Est-ce toujours vrai ?",
        "he" => "זוכר למה נכנסת לבוקס בפעם הראשונה? זה עדיין נכון?",
        "it" => "Ricordi cosa ti ha portato in un box la prima volta? È ancora così?",
        "nl" => "Weet je nog waarom je voor het eerst een box binnenliep? Klopt dat nog steeds?",
        "pt-PT" => "Lembras-te de porque entraste numa box pela primeira vez? Ainda é assim?",
        "ru" => "Помнишь, что впервые привело тебя в зал? Это всё ещё так?"
      }
    },
    %{
      title: %{
        "ar" => "الحركة التي تتجنبها",
        "bg" => "Движението, което избягваш",
        "de" => "Die Übung, die du meidest",
        "el" => "Η κίνηση που αποφεύγεις",
        "en" => "The move you avoid",
        "es" => "El movimiento que evitas",
        "fr" => "Le mouvement que tu évites",
        "he" => "התרגיל שאתה מתחמק ממנו",
        "it" => "Il movimento che eviti",
        "nl" => "De beweging die je ontwijkt",
        "pt-PT" => "O movimento que evitas",
        "ru" => "Движение, которого ты избегаешь"
      },
      prompt: %{
        "ar" => "Burpees أو wall balls أو thrusters؟ أي حركة تتجنبها، وكيف تعمل عليها؟",
        "bg" => "Burpees, wall balls, thrusters? Кое движение избягваш и как работиш по него?",
        "de" =>
          "Burpees, Wall Balls, Thrusters? Welche Übung meidest du, und wie arbeitest du daran?",
        "el" => "Burpees, wall balls, thrusters; Ποια κίνηση αποφεύγεις και πώς τη δουλεύεις;",
        "en" =>
          "Burpees, wall balls, thrusters? Which move do you avoid, and how are you working on it?",
        "es" =>
          "¿Burpees, wall balls, thrusters? ¿Qué movimiento evitas y cómo lo estás trabajando?",
        "fr" =>
          "Burpees, wall balls, thrusters ? Quel mouvement évites-tu, et comment le travailles-tu ?",
        "he" => "ברפיז, וול בולס, תראסטרים? מאיזה תרגיל אתה מתחמק, ואיך אתה עובד עליו?",
        "it" => "Burpees, wall ball, thruster? Quale movimento eviti e come ci stai lavorando?",
        "nl" =>
          "Burpees, wall balls, thrusters? Welke beweging ontwijk je, en hoe werk je eraan?",
        "pt-PT" =>
          "Burpees, wall balls, thrusters? Que movimento evitas e como o estás a trabalhar?",
        "ru" =>
          "Burpees, wall balls, thrusters? Какое движение ты обходишь стороной и как над ним работаешь?"
      }
    },
    %{
      title: %{
        "ar" => "المدرب الذي غيّرك",
        "bg" => "Треньорът, който те промени",
        "de" => "Der Coach, der dich verändert hat",
        "el" => "Ο coach που σε άλλαξε",
        "en" => "The coach who changed you",
        "es" => "El coach que te cambió",
        "fr" => "Le coach qui a tout changé",
        "he" => "המאמן ששינה אותך",
        "it" => "Il coach che ha fatto la differenza",
        "nl" => "De coach die je veranderde",
        "pt-PT" => "O coach que te mudou",
        "ru" => "Тренер, который тебя изменил"
      },
      prompt: %{
        "ar" => "نصيحة لم تنسها أبدًا. ما هي، ومن قالها لك؟",
        "bg" => "Съвет, който никога не забрави. Какъв беше и кой ти го даде?",
        "de" => "Ein Rat, den du nie vergessen hast. Wie lautete er, und von wem kam er?",
        "el" => "Μια συμβουλή που δεν ξέχασες ποτέ. Ποια ήταν και ποιος ή ποια σου την είπε;",
        "en" => "One piece of advice you never forgot. What was it, and who gave it to you?",
        "es" => "Un consejo que nunca olvidaste. ¿Cuál fue y quién te lo dio?",
        "fr" => "Un conseil que tu n'as jamais oublié. Lequel, et qui te l'a donné ?",
        "he" => "עצה אחת שלא שכחת אף פעם. מה היא הייתה, ומי נתן לך אותה?",
        "it" => "Un consiglio che non hai mai dimenticato. Qual era e chi te l'ha dato?",
        "nl" => "Eén advies dat je nooit vergat. Wat was het, en van wie kwam het?",
        "pt-PT" => "Um conselho de que nunca te esqueceste. Qual foi e quem to deu?",
        "ru" => "Совет, который запомнился навсегда. Какой он и кто его дал?"
      }
    }
  ]

  @year_in_review %{
    title: %{
      "ar" => "حصاد عامك",
      "bg" => "Твоята година",
      "de" => "Dein Jahresrückblick",
      "el" => "Ο απολογισμός της χρονιάς",
      "en" => "Your year in review",
      "es" => "Tu año en resumen",
      "fr" => "Ton bilan de l'année",
      "he" => "סיכום השנה שלך",
      "it" => "Il tuo anno in sintesi",
      "nl" => "Jouw jaaroverzicht",
      "pt-PT" => "O teu ano em revista",
      "ru" => "Итоги года"
    },
    prompt: %{
      "ar" => "ثلاثة أشياء حققتها هذا العام، وشيء واحد تريده في العام القادم.",
      "bg" => "Три неща, които постигна тази година, и едно, което искаш за следващата.",
      "de" =>
        "Drei Dinge, die du dieses Jahr geschafft hast, und eins, das du nächstes Jahr willst.",
      "el" => "Τρία πράγματα που πέτυχες φέτος και ένα που θέλεις για την επόμενη χρονιά.",
      "en" => "Three things you achieved this year, and one you want next year.",
      "es" => "Tres cosas que lograste este año y una que quieres para el próximo.",
      "fr" =>
        "Trois choses que tu as réussies cette année, et une que tu veux pour l'an prochain.",
      "he" => "שלושה דברים שהשגת השנה ואחד שאתה רוצה בשנה הבאה.",
      "it" => "Tre cose che hai ottenuto quest'anno e una che vuoi per il prossimo.",
      "nl" => "Drie dingen die je dit jaar bereikte, en één die je volgend jaar wilt.",
      "pt-PT" => "Três coisas que conseguiste este ano e uma que queres para o próximo.",
      "ru" => "Три твоих достижения этого года и одна цель на следующий."
    }
  }

  @new_year_goal %{
    title: %{
      "ar" => "عام جديد، هدف جديد",
      "bg" => "Нова година, нова цел",
      "de" => "Neues Jahr, neues Ziel",
      "el" => "Νέα χρονιά, νέος στόχος",
      "en" => "New year, new goal",
      "es" => "Año nuevo, objetivo nuevo",
      "fr" => "Nouvelle année, nouvel objectif",
      "he" => "שנה חדשה, מטרה חדשה",
      "it" => "Anno nuovo, obiettivo nuovo",
      "nl" => "Nieuw jaar, nieuw doel",
      "pt-PT" => "Ano novo, objetivo novo",
      "ru" => "Новый год — новая цель"
    },
    prompt: %{
      "ar" => "اكتب هنا هدفك للعام الجديد. بعد شهر، اقرأه مجددًا وانظر كم اقتربت منه.",
      "bg" =>
        "Напиши тук целта си за новата година. След месец я прочети отново и виж докъде стигна.",
      "de" =>
        "Schreib hier dein Ziel für das neue Jahr auf. Lies es in einem Monat noch einmal und schau, wie nah du dran bist.",
      "el" =>
        "Γράψε εδώ τον στόχο σου για τη νέα χρονιά. Σε έναν μήνα ξαναδιάβασέ τον και δες πόσο κοντά έφτασες.",
      "en" =>
        "Write your goal for the new year here. In a month, read it again and see how close you got.",
      "es" =>
        "Escribe aquí tu objetivo para el nuevo año. Dentro de un mes, reléelo y mira cuánto te has acercado.",
      "fr" =>
        "Écris ici ton objectif pour la nouvelle année. Dans un mois, relis-le et regarde le chemin parcouru.",
      "he" => "כתוב כאן את המטרה שלך לשנה החדשה. בעוד חודש, קרא אותה שוב ותראה כמה התקרבת.",
      "it" =>
        "Scrivi qui il tuo obiettivo per il nuovo anno. Tra un mese rileggilo e guarda quanta strada hai fatto.",
      "nl" =>
        "Schrijf hier je doel voor het nieuwe jaar op. Lees het over een maand terug en kijk hoe dichtbij je bent.",
      "pt-PT" =>
        "Escreve aqui o teu objetivo para o novo ano. Daqui a um mês, relê-o e vê o quanto te aproximaste.",
      "ru" =>
        "Запиши здесь свою цель на новый год. Через месяц перечитай её и оцени, что изменилось."
    }
  }

  def up do
    %{rows: rows} =
      repo().query!("""
      SELECT id, starts_on FROM palee_weekly_themes
      WHERE created_by_id IS NULL
      ORDER BY starts_on
      """)

    rows
    |> plan()
    |> Enum.each(fn {id, %{title: title, prompt: prompt}} ->
      repo().query!(
        """
        UPDATE palee_weekly_themes
        SET title = $1, prompt = $2, updated_at = now()
        WHERE id = $3 AND created_by_id IS NULL
        """,
        [title, prompt, id]
      )
    end)
  end

  # The seeded texts were only ever Greek and English placeholders; there is
  # nothing worth restoring.
  def down, do: :ok

  defp plan(rows) do
    {planned, _rest} =
      Enum.map_reduce(rows, @weeks, fn [id, monday], weeks ->
        cond do
          holds_new_year?(monday) -> {{id, @year_in_review}, weeks}
          holds_new_year?(Date.add(monday, -7)) -> {{id, @new_year_goal}, weeks}
          true -> next(id, weeks)
        end
      end)

    Enum.reject(planned, &is_nil/1)
  end

  defp next(_id, []), do: {nil, []}
  defp next(id, [theme | rest]), do: {{id, theme}, rest}

  defp holds_new_year?(monday) do
    sunday = Date.add(monday, 6)
    monday.year != sunday.year or (monday.month == 1 and monday.day == 1)
  end
end
