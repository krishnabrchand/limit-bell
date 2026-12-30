# LimitBell

LimitBell is a small Mac app that shows how much of your AI plan you have used. It works with Claude, Codex, ChatGPT and Gemini. It also shows when your limits start again. It can ring an alarm at that time, and also when you have used as much as you choose, for example 40% or 60%. If you want, it also tells you when your Claude Code and Codex tasks are done. You no longer have to guess, or open each service to check.

<img src="docs/images/panel-one-account.png" alt="The LimitBell panel with one Claude account: two usage bars, reset times, and alarms" width="340">

**[Download LimitBell](https://github.com/krishnabrchand/limit-bell/releases/latest)** (on that page, click `LimitBell.dmg`). The first time you open it, macOS shows a warning. See [Install LimitBell](#install-limitbell).

## Contents

1. [Words used in this guide](#1-words-used-in-this-guide)
2. [What you see](#2-what-you-see)
3. [How it works](#3-how-it-works)
4. [What you need](#4-what-you-need)
5. [Install, update and uninstall](#5-install-update-and-uninstall)
6. [First setup](#6-first-setup)
7. [Everyday use](#7-everyday-use)
8. [Several accounts at one provider](#8-several-accounts-at-one-provider)
9. [Plans with only a weekly limit, or with no limits](#9-plans-with-only-a-weekly-limit-or-with-no-limits)
10. [Problems and questions](#10-problems-and-questions)
11. [Known limits of the app](#11-known-limits-of-the-app)
12. [For developers](#12-for-developers)

**New here?** Read [section 5](#5-install-update-and-uninstall) to install the app, then [section 6](#6-first-setup) to set it up.

## 1. Words used in this guide

| Word | Meaning |
| --- | --- |
| Provider | The company service that you use: Claude, Codex, ChatGPT or Gemini |
| Plan | What you pay for (or get for free) at a provider, for example Pro or Team |
| 5-hour limit | How much you can use in a period of five hours |
| Weekly limit | How much you can use in one week |
| Reset | The moment when a limit starts again from 0% |
| Menu bar | The thin bar at the top of the Mac screen, with the clock |
| Panel | The small window that opens when you click LimitBell in the menu bar |
| Account | One login at one provider. LimitBell can show several |
| Claude Code | A tool from Anthropic that you use in Terminal. LimitBell gets the Claude numbers from it |
| Codex | A tool from OpenAI, also inside the ChatGPT app. LimitBell gets the Codex and ChatGPT numbers from it |
| Status line | A line of text at the bottom of Claude Code. You can connect it to LimitBell, but you do not have to |
| Token | A small unit that AI services use to count usage. LimitBell's Settings say "It uses no tokens". This means that checking your numbers does not use up your limit |
| Terminal | An app on every Mac where you type commands. To open it, press Command-Space, type `Terminal`, and press Return |
| `~` | A short way to write your own home folder |

## 2. What you see

### In the menu bar

You see a bell and a number, for example **76%**. This means that you have **used** 76% of your 5-hour limit, so 24% is left. If your plan has only a weekly limit, the number is for the week.

If you see only the bell, there is no number to show now. Click the bell to see why. Another reason can be that the account is not turned on for the menu bar. See [Choose the accounts in the menu bar](#choose-the-accounts-in-the-menu-bar).

While LimitBell rings, the name of the alarm replaces the number until you click **Stop** or **Snooze**. If more alarms are waiting, you also see how many, for example **Weekly report +2**.

LimitBell has no icon in the Dock and no main window. The bell is the app.

### In the panel

Click the bell to open the panel. Each account has its own card.

<img src="docs/images/panel-several-accounts.png" alt="The panel with four accounts: Claude, Codex, ChatGPT and Gemini" width="340">

- **The bar and the percentage** show how much you have used. The bar changes to orange at 70% and to red at 90%. (The pictures in this guide show all bars in gray.)
- **The time** on the right shows how long it is until the reset. `2h 14m` means 2 hours and 14 minutes.
- **A small bell** means that a reset alarm or a usage alarm is on.
- **The small word** next to the name, such as Team or Pro, is your plan.
- **An orange triangle** means old data: the numbers are more than 30 minutes old.

If you have more than one account, click the top line of a card (the name or the arrow) to open it. Click the top line again to close it. The rest of the card does not open it. An open card shows the alarms, and when the numbers were last updated. A card without real numbers, such as Gemini, also has an **Adjust** button for [the reset time](#set-a-reset-time-yourself). If you have only one account, its card is always open.

At the bottom of the panel you find **Add account**, a gear for **Settings**, and a power button to **quit LimitBell**.

## 3. How it works

LimitBell does not have a login of its own. It asks a tool that is already on your Mac, and that tool uses its own login. If you click **Sign in…**, LimitBell starts the sign-in of that tool, and you finish it in your browser.

```text
   Anthropic              OpenAI
       |                     |
       v                     v
  Claude Code tool       Codex tool              You
  (for Claude)           (for Codex, ChatGPT)    (for Gemini)
       |                     |                     |
       |  used % and         |  used % and         |  reset
       |  reset time         |  reset time         |  time
       v                     v                     v
  +-------------------------------------------------------+
  |               LimitBell, on your Mac                  |
  +-------------------------------------------------------+
       |                     |                     |
       v                     v                     v
  Menu bar number          Panel                Alarms
```

| Provider | Where the numbers come from |
| --- | --- |
| Claude | The Claude Code tool on your Mac. LimitBell asks it for your limits. It sends no message, so it does not use up your limit |
| Codex | The Codex tool on your Mac |
| ChatGPT | The same Codex tool. OpenAI is moving ChatGPT and Codex to [one shared allowance](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits) on Plus, Pro and Business plans. Quick text chats do not count |
| Gemini | You. Google offers no official way for other apps to read the usage, so you set the reset times yourself |

**How often it checks.** LimitBell asks once a minute. It also asks when you open the panel, if the last answer is 10 seconds old or more, and when the Mac wakes. If a check fails, LimitBell keeps the last numbers and waits longer each time: 1, 2, 5, and then 10 minutes. You see a message after the second failure in a row. The first good answer brings back the check once a minute.

**Your privacy.**

- LimitBell never reads your passwords or the saved logins of the tools. If Claude Code is not signed in, LimitBell only checks whether its file `.claude.json` notes an account, not which one. During a sign-in, it keeps the link for the browser in memory for **Copy link**, and forgets it at the end. It does not save it.
- LimitBell has no server and makes no internet connections itself. Only the tools contact their own provider.
- Your settings, alarms and last numbers stay on your Mac. See [where LimitBell keeps its data](#where-limitbell-keeps-its-data).

**Is this official?** LimitBell is not made by Anthropic, OpenAI or Google. Anthropic marks the request that LimitBell uses as experimental, so an update of Claude Code can break it. Anthropic's documentation does not say whether other apps may read the limits in this way.

## 4. What you need

You need a Mac with **macOS 14 or later**. It can have an Apple chip or an Intel chip.

You also need this for each provider:

| Provider | What you need |
| --- | --- |
| Claude | A paid Claude plan (Pro, Max, Team or Enterprise), and the **Claude Code** command-line tool, signed in with it. A free account cannot sign in there. The Claude desktop app alone is not enough, because LimitBell cannot use its login |
| Codex | The **Codex** tool **or** the ChatGPT app (it has the Codex tool inside), signed in |
| ChatGPT | The same as for Codex |
| Gemini | Nothing |

A *command-line tool* is a program that you use in Terminal. You can sign in with a button in LimitBell. [Section 6](#6-first-setup) shows each step.

## 5. Install, update and uninstall

### Install LimitBell

Get the newest `LimitBell.dmg` from the [download page](https://github.com/krishnabrchand/limit-bell/releases/latest). If someone sent you the file, only open it if you know and trust that person.

1. Double-click `LimitBell.dmg`. A window opens with **LimitBell** and a shortcut to **Applications**.
2. In this window, drag **LimitBell** onto **Applications**. Then close the window. In the sidebar of Finder, click the eject button next to **LimitBell**. You can now delete `LimitBell.dmg`.
3. Open your **Applications** folder and double-click **LimitBell**. The first time, macOS stops it and shows a warning, because the app is not registered with Apple. This is expected.
4. In the warning, click **Done**. Do **not** click **Move to Trash**. (An older macOS can show **Cancel** instead of **Done**.)
5. Open **System Settings > Privacy & Security** and scroll down to **Security**.
6. Next to the message about LimitBell, click **Open Anyway**. You see this button for about one hour after step 3. If it is gone, do step 3 again.
7. macOS asks one more time. Click **Open**, or **Open Anyway** if the button has that name. Enter your Mac password if macOS asks for it.
8. Look for the bell in the menu bar, at the top right of the screen.

You do this only once for each copy that you download. Apple explains the same steps in [Safely open apps on your Mac](https://support.apple.com/en-us/102445). On a work Mac, your company can block this. Then ask your IT support.

Now go to [First setup](#6-first-setup).

### Install from the build folder

Use these steps if you have the project and build the app yourself.

1. If LimitBell is running, click the bell and then the power button to quit it.
2. Build the app. See [Build](#build).
3. Show the finished app in Finder. Run this in the project folder:

   ```bash
   open build/Release/Build/Products/Release
   ```

4. Drag **LimitBell** into **Applications**. If macOS asks, choose **Replace**.
5. Open LimitBell from **Applications**. If it is new for you, go to [First setup](#6-first-setup).

Always use the copy in Applications. The copy in the build folder uses the same settings, so do not run both at the same time.

### Update

LimitBell does not update itself, and it does not tell you about new versions. The newest one is always on the [download page](https://github.com/krishnabrchand/limit-bell/releases/latest). When you have the new file:

1. Click the bell, then the power button, to quit LimitBell.
2. Double-click the new `LimitBell.dmg`.
3. In the window that opens, drag **LimitBell** onto **Applications** and choose **Replace**.
4. Open **LimitBell** from **Applications**, not from this window. Do the **Open Anyway** steps again if macOS asks.

Your accounts, times and alarms stay.

### Uninstall

Do the steps in this order.

1. Disconnect everything that you connected. If you never clicked **Connect**, skip this step.
   - **Tasks:** in **Settings > Tasks**, click **Disconnect** in each row that has this button. It is not enough to remove your accounts, because the normal folders stay connected.
   - **Status line:** in **Settings > Accounts**, select each Claude account, and click **Disconnect** next to **Status line (optional)**. This gives Claude Code its old setting back. If you do not see the row, see [The status line row is missing](#the-status-line-row-is-missing).
2. In **Settings > General**, turn off **Open at login**.
3. Click the bell, then the power button, to quit LimitBell.
4. Move **LimitBell** from Applications to the Trash.
5. If you also want to delete your accounts, alarms and saved numbers, run these two commands in Terminal, one at a time. See [How to use Terminal](#how-to-use-terminal). You cannot undo this.

   ```bash
   defaults delete app.limitbell.LimitBell
   ```

   ```bash
   rm -r ~/Library/Application\ Support/LimitBell
   ```

Did you delete the app before step 1? Install it again, click **Disconnect**, and then uninstall it.

If you connected the status line or the tasks, the backups of the changed files stay in `~/.claude` and `~/.codex`, or in the folder of the second login. They do no harm. The table below shows their names.

### Where LimitBell keeps its data

| Place | What is in it |
| --- | --- |
| `~/Library/Preferences/app.limitbell.LimitBell.plist` | Your accounts, reset times, alarms, choices, and the last numbers |
| `~/Library/Application Support/LimitBell/` | An empty work folder for Claude Code, and the files for the optional status line and the tasks. During a sign-in also a small helper that opens your browser |
| `~/Library/Application Support/LimitBell/unreadable-settings-<date>.json` | Only if LimitBell could not read your settings: a copy of them. See [the question about lost accounts](#questions) |
| `~/.claude/settings.json.limitbell-<date>.bak` | Backups of your Claude Code settings. LimitBell makes one each time you connect or disconnect the status line or the tasks. For a second login they are in that login's folder |
| `~/.codex/hooks.json.limitbell-<date>.bak` | Backups of your Codex hooks. LimitBell makes one each time you connect or disconnect the Codex tasks, if the file was there before |

## 6. First setup

When you open LimitBell for the first time, it already has one Claude account. If you do not use Claude, add your own provider with the steps below, and then [remove the Claude account](#remove-an-account).

The menu bar shows a number only for accounts where **Show in the menu bar** is on. It is on for the first account, but **off** for accounts that you add later. The steps below tell you when to turn it on.

### Sign in with your browser

If the tool is installed but nobody is signed in, the card has the button **Sign in…**. You also find it in **Settings > Accounts**.

1. Click **Sign in…**. Your browser opens the page of the provider.
2. Sign in there with the account that has your plan, and allow the access. The panel can close in the meantime.
3. Click the bell to see the numbers.

- **Does the browser have the wrong account?** Click **Copy link** on the card, open a private window in your browser, and paste the link there. Use a browser on this Mac.
- **Did you change your mind?** Click **Cancel**. LimitBell also stops after 10 minutes. You can only do one sign-in at a time.
- **Does it not work?** The card tells why, and shows a command for Terminal. This is the second way to sign in.

LimitBell starts the sign-in of Claude Code or Codex for you. The tool keeps the login, and LimitBell does not see your password. So the same login also counts when you use the tool in Terminal.

### How to use Terminal

You need Terminal only to install Claude Code, or if the button **Sign in…** does not work. You do not have to know any commands.

1. Press Command-Space, type `Terminal`, and press Return. A window with text opens.
2. Copy one command from this guide. Copy only the command itself, not the words around it.
3. Click the Terminal window, press Command-V to paste, and press Return.
4. Wait until the command has finished. Then do the same with the next command. If Claude Code opens, answer its questions on the screen.
5. When you have signed in and you see the numbers in LimitBell, you can close the Terminal window. If macOS asks about running processes, click **Terminate**.

Is this your first time with Terminal? Anthropic has a short [terminal guide for new users](https://code.claude.com/docs/en/terminal-guide). It also shows how to install Claude Code. Follow the Terminal steps there. The desktop app on that page is not enough for LimitBell.

### Claude

You need a paid Claude plan, such as Pro, Max, Team or Enterprise. **A free account cannot sign in to Claude Code**, so LimitBell cannot show its limits. If your account is free, click **Plan has no limits** on the card, or [remove the account](#remove-an-account).

1. Click the bell in the menu bar. If you see numbers, you are done.
2. If the card says that Claude Code **was not found on this Mac**, install it. If you are new to Terminal, follow the [terminal guide for new users](https://code.claude.com/docs/en/terminal-guide). There is also a [setup page with more details](https://code.claude.com/docs/en/setup). Then click the bell again. LimitBell can need a minute to find it.
3. If the card says that Claude Code **is not signed in**, click **Sign in…** and finish the sign-in in your browser. Use the account that has your paid Claude plan. See [Sign in with your browser](#sign-in-with-your-browser). You need this also if you are signed in to the Claude app.

**The second way, in Terminal:** type this command and press Return. See [How to use Terminal](#how-to-use-terminal).

```bash
claude auth login
```

### Codex

1. Install the Codex tool with [OpenAI's guide](https://learn.chatgpt.com/docs/codex/cli). Or install the ChatGPT app in your Applications folder, because it has the Codex tool inside.
2. Click the bell, then **Add account > Codex**. The Settings window opens with the new account.
3. If it says that Codex **is not signed in**, click **Sign in…** and finish the sign-in in your browser. See [Sign in with your browser](#sign-in-with-your-browser).
4. Turn on **Show in the menu bar**. If you skip this step, the menu bar does not show Codex.
5. Click the bell again to see the numbers.

**The second way, in Terminal:** use one of these commands. See [How to use Terminal](#how-to-use-terminal).

If you installed the Codex tool:

```bash
codex login
```

If you have only the ChatGPT app:

```bash
/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex login
```

### ChatGPT

1. Install the ChatGPT app in your Applications folder, or the Codex tool. See [Codex](#codex).
2. Click the bell, then **Add account > ChatGPT**. The Settings window opens with the new account.
3. If it says that Codex **is not signed in**, click **Sign in…** and use your ChatGPT account. Then turn on **Show in the menu bar**. If you skip this step, the menu bar does not show ChatGPT.
4. Click the bell again to see the numbers.

If you use the same login for ChatGPT and Codex, both cards show the same numbers. One of them is enough.

### Gemini

1. Click the bell, then **Add account > Gemini**.
2. Click the bell again. Click the top line of the Gemini card (the name or the arrow) to open it.
3. Set the reset times with **Adjust**. See [Set a reset time yourself](#set-a-reset-time-yourself).

LimitBell shows the time until the reset for Gemini, but no percentage. To see Gemini in the menu bar:

1. In **Settings > Accounts**, select Gemini and turn on **Show in the menu bar**.
2. In **Settings > General**, set **Show** to **Time until reset** or **Usage and time**. With **Usage**, Gemini shows nothing.

### Optional: the Claude status line

You do not need this. It is a second way to get the Claude numbers, and a backup if the normal way stops working. [Anthropic says](https://code.claude.com/docs/en/statusline) that Claude Code gives these numbers only on Pro, Max and Ultra plans. On other plans, such as Team, the status line may bring no numbers.

The *status line* is a line of text at the bottom of Claude Code in Terminal. If you connect it, LimitBell also gets new numbers after each reply in Terminal. It saves only the limits, not your messages.

1. Open **Settings > Accounts** and select your Claude account.
2. Next to **Status line (optional)**, click **Connect**. If you do not see this row, see [The status line row is missing](#the-status-line-row-is-missing).

This changes the file `settings.json` of Claude Code. LimitBell makes a backup next to it first. **Disconnect** puts the old setting back.

If you already have a status line, it keeps working and looks the same. If you do not have one, Claude Code now shows your usage at the bottom, for example `5h 24%  week 41%`, if your plan gives these numbers.

## 7. Everyday use

To open Settings, click the bell and then the gear. Settings has three pages: **Accounts**, **Tasks** and **General**. You change the page with the three buttons at the top of the Settings window. While LimitBell is running, Settings opens on the page that you used last. The pictures in this guide do not show these buttons.

### Set a reset time yourself

You need this only where LimitBell does not get real numbers. Everywhere else LimitBell knows the reset time from the provider, so there is no **Adjust** button.

| Account | **Adjust** |
| --- | --- |
| Gemini | Yes |
| Claude, Codex or ChatGPT, and LimitBell shows a percentage | No |
| Claude, Codex or ChatGPT, but no numbers have come yet, for example because the tool is not installed or not signed in | Yes, until the first numbers come |
| Claude, Codex or ChatGPT with **Read usage automatically** turned off in **Settings > Accounts** | Yes |

<img src="docs/images/gemini-adjust.png" alt="The panel with one Gemini account. Each limit has an Adjust button. The 5-hour time is marked as set by you, and the weekly time is not set" width="340">

The button opens this box:

<img src="docs/images/adjust-reset-time.png" alt="Two Adjust boxes: the upper one for the 5-hour limit, the lower one for the weekly limit" width="322">

*Above: the 5-hour limit. Below: the weekly limit.*

1. Click the bell. If you have several accounts, click the top line of the card (the name or the arrow) to open it.
2. Click **Adjust** next to the limit.
3. Turn on **Set the reset time myself**.
4. Do one of these:
   - **Exact time:** choose the time. For the weekly limit, also choose the day.
   - **Time left:** under **Or enter the time left**, type the days, hours and minutes, and click **Set**.
5. Click **Done**.

Good to know:

- A time that you set shows **(set by you)**.
- When real numbers come, the time from the provider always counts, for the reset alarm too. LimitBell keeps your own time, but does not use it. It counts again if you turn off **Read usage automatically**.
- **Adjust** does not come back when one check fails, or right after a reset. If the numbers stay away for a long time, turn off **Read usage automatically**. Then you can set the times.
- A weekly time repeats every week. A 5-hour time is for one reset only, so set it again for the next one.

### Turn on a reset alarm

1. Click the bell. If you have several accounts, click the top line of the card (the name or the arrow) to open it.
2. Turn on **Reset alarm** under the 5-hour limit or the weekly limit.
3. Choose when it rings: **At the reset**, or **5**, **10**, **15**, **30** or **60 min before**.
4. For another time, choose **Custom** and enter the time before the reset. The 5-hour limit has hours and minutes. The weekly limit also has days.

If macOS asks to show notifications, click **Allow**. The alarm stays on for later resets too, when LimitBell knows the new time.

### Add a usage alarm

A usage alarm rings when you have used as much of a limit as you choose, for example 40% and 60%.

<img src="docs/images/usage-alarms.png" alt="The panel with one Claude account. Under the 5-hour limit there are five usage alarms: 35%, 40%, 60%, 75% and 100%" width="340">

1. Click the bell. If you have several accounts, click the top line of the card (the name or the arrow) to open it.
2. Next to **Usage alarms**, under the 5-hour limit or the weekly limit, click **Add**.
3. Type the percentage, from 1 to 100, and press Return. You can also use the small arrows.
4. Click **Add** again for one more. Each limit can have up to 10.

To remove one, click the **x** next to it.

Good to know:

- Each percentage rings once, and again after the next reset.
- If you have already used that much, it does not ring now. The panel tells you that it rings in the next period. A *period* is the time from one reset to the next.
- **The alarm can come about a minute late.** LimitBell asks for the numbers once a minute. If your usage grows fast, the number in the alarm can be higher than the one you chose. If it passes several of your percentages at once, you get one alarm.
- If you reach the next percentage while the alarm for the last one still rings or is snoozed, the new alarm replaces it. After the reset, LimitBell stops an old usage alarm by itself.
- If LimitBell was closed or the Mac slept, the alarm rings when LimitBell gets the next numbers, but only before the reset.
- You see **Usage alarms** only where LimitBell gets real numbers. Gemini does not have them, and accounts where you set the times yourself do not have them either.
- If you sign in with another account in the same folder, click **Clear saved usage** in **Settings > Accounts**. Your percentages stay, and the usage alarms start again for the new account. LimitBell cannot notice the change by itself, so without this click a usage alarm can stay silent until the next reset.

### Know when Claude and Codex tasks are done

If you give Claude Code or Codex a long task, or several at once, LimitBell can tell you when one of them is done, or when all are. It also waits for the agents that work in the background.

<img src="docs/images/claude-tasks-window.png" alt="The alarm window: All Claude tasks are done, 2 tasks, 4 minutes, with the buttons Stop and Snooze" width="380">

1. Open **Settings > Tasks**.
2. Click **Connect** next to **Claude Code**, **Codex**, or both. This adds a few entries, called *hooks*, to a file of the tool: `settings.json` of Claude Code, or `hooks.json` of Codex. If the file is there, LimitBell makes a backup next to it first. Your other settings and hooks stay. **Disconnect** removes only these entries. For Codex, there is [one more step](#allow-the-hooks-in-codex). If you see several rows for a tool, see [Which rows to connect](#which-rows-to-connect).
3. Choose **Off**, **Banner** or **Alarm** for each moment:

| Moment | At the start |
| --- | --- |
| **When each task finishes** | Off |
| **When all tasks are finished** | Alarm |
| **When a task waits for your answer** | Off |

4. Choose how long the work must take, at the start 2 minutes. LimitBell does not tell you about shorter work. With 0, every reply counts.

The choices are the same for both tools. **All tasks** means the tasks of Claude Code and Codex together. The message says which tool it was, for example **Codex finished: website**.

An **alarm** has a sound and a window with **Stop** and **Snooze**. A **banner** is a small, silent message at the top right. It goes away after about 6 seconds, or when you click it. It stays while the pointer is on it.

<img src="docs/images/claude-tasks-banner.png" alt="A banner: 3 Claude tasks finished, with the names of the projects" width="340">

The panel shows how many tasks run now. Below that, you see the last five that are done, and when.

#### Which rows to connect

**Settings > Tasks** has one row for each login folder. The first row of each tool is always the normal folder, `~/.claude` or `~/.codex`, also if no account in LimitBell uses it. The title of a row has the names of the accounts with this folder, for example **Claude Code – Work**.

- **Normal folder:** connect it if you work in the Claude app or the ChatGPT app, or in Terminal without naming a folder. The apps use this folder with every account, not only with the one in the title.
- **Another folder:** connect it if you work with your [second login](#8-several-accounts-at-one-provider) in Terminal.

You can connect both. The normal folder stays connected until you click **Disconnect** in its row, also if you change or remove accounts.

#### Allow the hooks in Codex

Codex runs new hooks only after you allow them. LimitBell cannot do this for you. Until then, **Settings > Tasks** shows **Waiting for the first task**.

1. Close Codex and open it again in Terminal. It says **Hooks need review**.
2. Choose **Review hooks** to look at them. The ones from LimitBell have `LimitBell/codex-tasks/hook.zsh` in their command.
3. If all hooks in the list are fine for you, choose **Trust all and continue**. You can also type `/hooks` in Codex at any time.
4. Give Codex a small task. The text in Settings then changes to **Connected**.

**The Codex part was tested without a real account:** with the real Codex tool in Terminal and its app server (version 0.172.0), and a small local program that plays the answers of the AI. It was not tested with a real Codex plan or in the ChatGPT app.

#### Good to know

- **It covers work on this Mac:** Claude Code in Terminal, in an editor, and in the Code tab of the Claude desktop app, and Codex on this Mac. It does not cover normal chats or tasks in the cloud.
- **One task** is one session of Claude Code or Codex, from your message to the end of the work. LimitBell calls it by the name of its project folder. In a git worktree, this is the name of the worktree folder.
- If several tasks finish close together, you get one message. The end of the last task is also the end of all, so you get only one message for it too. If one choice is **Banner** and the other **Alarm**, the alarm rings.
- A task that waits for your answer is not done. LimitBell tells you about a question if you do not answer it for some seconds. If you chose **Alarm**, click **Stop** in LimitBell too after you answer.
- A command that Claude started in the background, for example a server, does not count as work. The message then says that it still runs. For Codex it does not say so, because Codex does not tell.
- Codex does not say when a task stops with an error. LimitBell sees that a request failed and that no new one follows, and tells you after about 20 seconds.
- Codex does not say when you have answered its question. If you allow a command at once and it runs for a long time, you can still get the message that Codex waits.
- You get no message about a task that you stop or close yourself.
- If a task starts to work again while its alarm rings or is snoozed, the alarm goes away. It rings again when the work is done.
- After **Connect**, a task that already runs counts from your next message in it. If it is not counted, close it and open it again.
- LimitBell saves only the time, the kind of event, the name of the project folder, and the kinds of background tasks. It does not save your messages or the answers.

### Add your own alarm

You can set an alarm for anything, not only for your limits.

<img src="docs/images/own-alarm.png" alt="The panel with the form of an own alarm open: name, description, date and time, and Repeat" width="340">

1. In the panel, click **+** next to **My alarms**.
2. Type a **Name**.
3. If you want, type a **Description (optional)**. For example, write what you have to do. Press Return to start a new line. You see this text when the alarm rings.
4. Choose the date and time.
5. Next to **Repeat**, choose **Never**, **Daily** or **Weekly**.
6. Click **Done**.

The list shows the description below the time. If it is long, you see only the beginning. Click **Edit** to read or change all of it.

Use the switch to turn an alarm on or off. To delete it, click **Edit** and then **Delete**. An alarm that does not repeat turns itself off after it rings.

### When an alarm rings

If macOS allows notifications for LimitBell, you get a normal notification. If not, LimitBell opens this small window at the top right of the screen:

<img src="docs/images/alarm-window.png" alt="The alarm window with the name Weekly report, a description, and the buttons Stop and Snooze 10m" width="380">

The text tells you which alarm it is:

- **5-hour limit reset** and **Your usage is available again.** mean that you can continue to work.
- **resets in 10m** and **Reset:** with a time mean that the reset comes soon.
- **5-hour limit at 40%** and **Resets at** with a time tell you how much you have used. This is a [usage alarm](#add-a-usage-alarm).
- **The name of your own alarm**, with your description below it. If you did not write a description, you see **LimitBell alarm** there.

<img src="docs/images/usage-alarm-window.png" alt="The alarm window of a usage alarm: Side project, 5-hour limit at 65%, with the time of the reset" width="380">

If a description is long, scroll in the window to read all of it.

Then click one of the two buttons:

- **Stop** ends the alarm.
- **Snooze** makes it quiet now and lets it ring again later. The button shows how long it waits, for example **Snooze 10m**.

Until you click, the menu bar shows the name of the alarm instead of the number.

A snoozed alarm is at the top of the panel, with the time when it rings again. If you do not need it any more, click **Cancel** there. You can snooze an alarm as often as you like. To change how long it waits, see [Snooze length](#change-the-menu-bar-the-sound-and-the-start).

If you switch an alarm off, or change its name or description, a snooze that is already waiting stays as it was. It still rings, with the old text. To stop it, click **Cancel**. If you delete the alarm, its snooze goes too.

**If several alarms ring**, no alarm is lost. The window shows the one that has waited longest, and tells you how many more are waiting. When you click **Stop** or **Snooze**, the next one appears. In the panel, each alarm has its own buttons. If there are more than three, the panel shows the first three. After each click, the buttons wait half a second before they react again, so that a double-click does not stop the next alarm too. If another alarm starts to ring while you click, your click on the first one still counts. Only the buttons that are new, or that have just moved, wait half a second.

The sound plays once. If you want it to repeat until you react, turn on **Settings > General > Ring until I stop it**. This works only while LimitBell is running. You can then stop or snooze it in the alarm window, in the panel, or on the notification. On the notification, the button says only **Snooze**, without the time.

**Keep LimitBell open.** If notifications are off, alarms ring only while LimitBell is running and the Mac is awake. If the time of an alarm comes while LimitBell is closed, LimitBell does not ring for it later. This is different for a snoozed alarm, see below, and for a [usage alarm](#add-a-usage-alarm).

**If LimitBell closes before you click Stop**, the alarm rings again when you open LimitBell.

**If you snooze an alarm and then close LimitBell**, the snooze is kept. If it ends while LimitBell is closed, the alarm rings when you open LimitBell again. If it ended more than one hour before that, the alarm does not ring, and the panel shows it as **Missed**.

**If an alarm is more than one hour late**, for example after the Mac slept, it does not ring any more. The panel then shows it with the word **Missed** and its time, until you click **OK**.

### Change the menu bar, the sound, and the start

<img src="docs/images/settings-general.png" alt="The General page in Settings: Show, Open at login, Sound, Ring until I stop it, and Snooze length" width="560">

All of these are in **Settings > General**.

**Show** changes the text next to the bell:

| Choice | Example |
| --- | --- |
| **Usage** | 76% |
| **Time until reset** | 2h 14m |
| **Usage and time** | 76% · 2h 14m |
| **Icon only** | Only the bell |

**Open at login** starts LimitBell when you start your Mac and log in.

**Sound** changes the alarm sound. LimitBell plays the sound when you choose it.

**Snooze length** is the time that a snoozed alarm waits. Type the minutes, from 1 to 300 (5 hours), or use the small arrows. At the start it is 10 minutes. It is the same for all alarms.

### Choose the accounts in the menu bar

1. Open **Settings > Accounts** and select an account.
2. Turn **Show in the menu bar** on or off.

This is on for the first account, and off for accounts that you add later. (If your list is empty, it is on for the next account that you add.) So if you remove the first account, turn it on for another one. If you do not, you see only the bell.

With two or more accounts in the menu bar, each number has a name, for example `Work 76%   Home 41%`. Give each account a different name, or you cannot tell them apart.

### Rename, sort or remove accounts

- **Rename:** in **Settings > Accounts**, select the account and type a **Name**, for example Work or Home.
- **Sort:** drag the accounts up or down in the list.

#### Remove an account

1. Click the bell. If you have several accounts, click the top line of the card (the name or the arrow) to open it.
2. Click **Remove account**.
3. The card asks **Remove this account and its alarms?** Click **Remove**.

LimitBell forgets the times, reset alarms and usage alarms of this account. If the status line was connected, LimitBell disconnects it. It also disconnects the tasks of its folder, but not if this is the normal folder (`~/.claude` or `~/.codex`) or if another account uses it. Your real account at the provider does not change.

## 8. Several accounts at one provider

You can have, for example, a Claude account for work and a private one.

**Each login needs its own folder.** Claude Code and Codex keep one login in one folder. The normal folders are `~/.claude` and `~/.codex`. If you sign in with another account in the same folder, it replaces the first login. So you make a second folder for the second login.

### Step 1: add the account and sign in

<img src="docs/images/settings-accounts.png" alt="The Accounts page in Settings with a Codex account that uses its own folder" width="560">

1. Click the bell, then **Add account**, and choose the provider. The Settings window opens.
2. Type a **Name**, for example Work. LimitBell calls the second account **Account 2** until you change it.
   An orange text says that another account **already uses this login**. This is normal for a new account.
3. Click **Sign in…**, and sign in with the second account in your browser. If the browser has the wrong account, click **Copy link** and open the link in a private window. LimitBell makes a new folder for this login, for example `~/.claude-2` or `~/.codex-2`. It never uses a folder that is already there.
4. If you want this account in the menu bar, turn on **Show in the menu bar**.
5. Click the bell to see the numbers.

If you cancel the sign-in, LimitBell removes the new folder. If the sign-in was already finished in that moment, LimitBell keeps the folder and uses it. The account stays in the list, and you can try again or remove it.

#### The second way, in Terminal

Open Terminal. Copy the command for your provider, paste it, press Return, and sign in with the second account. See [How to use Terminal](#how-to-use-terminal).

For a second **Claude** login:

```bash
CLAUDE_CONFIG_DIR=~/.claude-work claude auth login
```

For a second **Codex** or **ChatGPT** login:

```bash
mkdir -p ~/.codex-work && CODEX_HOME=~/.codex-work codex login
```

If you have only the ChatGPT app:

```bash
mkdir -p ~/.codex-work && CODEX_HOME=~/.codex-work /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex login
```

You can use another name instead of `.claude-work` or `.codex-work`. Then tell LimitBell the folder:

1. In **Settings > Accounts**, select the new account. Next to **Account folder**, click **Choose…**.
2. Open your home folder and select the new folder, for example `.claude-work`. A name that starts with a dot is normally hidden, but this window shows it.

### Step 2: use the right login when you work

The normal command always uses the login in the normal folder. To work with the second one in Terminal, add its folder each time. You see the folder in **Settings > Accounts**, next to **Account folder**. For example:

```bash
CLAUDE_CONFIG_DIR=~/.claude-work claude
```

```bash
CODEX_HOME=~/.codex-work codex
```

If you want messages about [tasks](#know-when-claude-and-codex-tasks-are-done) of the second login too, click **Connect** in its row in **Settings > Tasks**.

### Change the default account

The *default account* is the one in the normal folder: `~/.claude` for Claude Code, and `~/.codex` for Codex. The commands `claude` and `codex` use it when you do not name a folder.

This example starts with a work account in the normal folder. You want your private account there instead. In LimitBell the two accounts are called **Work** and **Private**.

**The app and the tool can have different accounts.** The Claude desktop app has its own sign-in. Claude Code in Terminal has another one, in `~/.claude`, and LimitBell reads that one. The limits count for each account. So if you use the same account in the app and in Terminal, both use up the same limits. For the ChatGPT app this is different. See [Codex and ChatGPT](#codex-and-chatgpt-change-the-default-in-terminal).

#### With the buttons in LimitBell

This works for Claude, Codex and ChatGPT.

1. Give the work account its own folder: click the bell, then **Add account**, and choose the provider. Type the name **Work**, click **Sign in…**, and sign in with your **work** account.
2. In **Settings > Accounts**, select the first account, which has the normal folder. Change its name to **Private**.
3. Click **Sign in with another account…**. LimitBell asks first, because the new account replaces the login in this folder. Click **Sign in**, and sign in with your **private** account. LimitBell clears the old numbers by itself.

The alarms stay with the first account in the list, which is now **Private**. Set the alarms for **Work** again. If you want to keep them with the work account, use the second way in Terminal.

#### Claude: change the default in Terminal

1. Sign in with your **work** account in a new folder:

   ```bash
   CLAUDE_CONFIG_DIR=~/.claude-work claude auth login
   ```

2. In LimitBell, open **Settings > Accounts** and select your work account. Next to **Account folder**, click **Choose…** and select `.claude-work` in your home folder.
3. Sign in with your **private** account in the normal folder:

   ```bash
   claude auth login
   ```

   If your browser opens with the wrong account, change the account there, or open the link in a private window. If Claude Code says that you are already signed in, sign out first with `claude auth logout`, and then sign in.
4. Check both folders:

   ```bash
   claude auth status
   ```

   ```bash
   CLAUDE_CONFIG_DIR=~/.claude-work claude auth status
   ```

   The answer shows if you are signed in (`loggedIn`), the account (`email`), and the folder (`configDirectory`). If you do not see an email address, see [Which account is it?](#which-account-is-it).
5. In LimitBell, click the bell, then **Add account > Claude**. Type the name **Private**. Do not change its folder. If you want it in the menu bar, turn on **Show in the menu bar**.

#### Codex and ChatGPT: change the default in Terminal

The steps are the same, with `~/.codex` and `~/.codex-work`. The new folder must be there before you sign in, so the first command makes it.

**Something is different here: the ChatGPT app uses the folder `~/.codex` too.** So a new default account should also change the account in the app. And if you sign in to the app with another account, `~/.codex` should change too. The files of the app show this (version 26.1209), but it was not tested with two real accounts.

If you have only the ChatGPT app, write `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex` instead of `codex` in each command.

1. Sign in with your **work** account in a new folder:

   ```bash
   mkdir -p ~/.codex-work && CODEX_HOME=~/.codex-work codex login
   ```

2. In LimitBell, open **Settings > Accounts**, select your work account, and choose `.codex-work` as its **Account folder**. If you have a Codex and a ChatGPT account for work, do this for both.
3. Sign in with your **private** account in the normal folder:

   ```bash
   codex login
   ```

   If your browser opens with the wrong account, change the account there. If it does not work, sign out first with `codex logout`, and then sign in.
4. Check both folders:

   ```bash
   codex login status
   ```

   ```bash
   CODEX_HOME=~/.codex-work codex login status
   ```

   This shows only **Logged in using ChatGPT** or **Not logged in**. It does not name the account. See [Which account is it?](#which-account-is-it).
5. In LimitBell, click the bell, then **Add account > Codex** (or **ChatGPT**). Type the name **Private**. Do not change its folder. If you want it in the menu bar, turn on **Show in the menu bar**.

#### Which account is it?

Compare the numbers. LimitBell shows the plan, the percentages and the reset times of each account. Open the usage page of the provider in your browser, signed in with the account that you want to check. If the plan and the reset times are the same as in LimitBell, it is this account.

#### What changes

- **The command without a folder** now uses the private account. For the work account, write the folder each time. See [Step 2](#step-2-use-the-right-login-when-you-work).
- **Your own settings stay in the normal folder.** For example, your rules, settings and earlier conversations stay in `~/.claude` or `~/.codex`. The new work folder starts without them.
- **Alarms:** with the second way in Terminal, the alarms of the work account stay. LimitBell reads its numbers again from the new folder.
- **Tasks:** if the normal folder was connected, it stays connected. The work folder has its own row in **Settings > Tasks**. See [Which rows to connect](#which-rows-to-connect). For Codex, you also have to [allow the hooks](#allow-the-hooks-in-codex) there, because Codex keeps this for each folder.
- **Status line:** if you connected the optional [status line](#optional-the-claude-status-line) of Claude Code, LimitBell disconnects it when you choose another folder for the account. Click **Connect** again for each account.

### Common mistakes

| Mistake | What happens | What to do |
| --- | --- | --- |
| Two accounts of one provider use the same folder | Only the first account in the list shows numbers. The other card says that it has no login of its own | Click **Sign in…** on that card |
| You choose the data folder of a desktop app, such as the Claude or ChatGPT app | LimitBell says **This folder does not work** and keeps the old folder | You do not have to choose a folder for your first login. For a second one, click **Sign in…**, or choose the folder that you made in Terminal |
| You sign in with another account in the same folder in Terminal | The card can show numbers of the old account for a while | Click **Clear saved usage** in **Settings > Accounts**. This also stops the [usage alarms](#add-a-usage-alarm) of the old account. **Sign in with another account…** in Settings does this by itself |

A Codex account and a ChatGPT account can use the same folder. They then show the same numbers. If you click **Clear saved usage**, do it for both.

## 9. Plans with only a weekly limit, or with no limits

You normally do not have to do anything. LimitBell shows the limits that the provider reports.

- **Only a weekly limit:** the card shows only the week, and the menu bar shows the weekly number. For example, OpenAI says that ChatGPT Pro and Business Premium have only a weekly limit (December 2026).
- **No limits:** the card says **This plan reports no limits.**

You can also choose it yourself in **Settings > Accounts > Limits on this plan**:

| Choice | What LimitBell shows |
| --- | --- |
| **As reported** | What the provider reports. Accounts where you set the times yourself have **5-hour and weekly** here instead |
| **Weekly only** | Only the weekly limit. Useful for Gemini, if your plan has no 5-hour limit |
| **No limits** | No bars, no reset alarms and no usage alarms. LimitBell stops asking for this account |

## 10. Problems and questions

### Try this first

1. Read the message on the card, and find it in the tables below.
2. After you fix something, wait one minute. Then close the panel and open it again. This makes LimitBell ask again.

### Messages on an account card

| Message | What it means and what to do |
| --- | --- |
| **Asking Claude Code…** or **Asking Codex…** | LimitBell waits for the first answer. This can take up to 30 seconds |
| **Claude Code was not found on this Mac. Install it and sign in, or set the times yourself.** | Install Claude Code. See [Claude](#claude). If it is installed, see [The tool is installed, but LimitBell does not find it](#the-tool-is-installed-but-limitbell-does-not-find-it). To set the times yourself, see [I cannot find Adjust](#i-cannot-find-adjust) |
| **Codex was not found on this Mac. Install Codex or the ChatGPT app, or set the times yourself.** | Install one of them. The ChatGPT app must be in the Applications folder. See [Codex](#codex). To set the times yourself, see [I cannot find Adjust](#i-cannot-find-adjust) |
| **Claude Code … is not signed in with a Claude plan. The Claude app has its own sign-in, which does not count here.** | Click **Sign in…** below the message. See [Sign in with your browser](#sign-in-with-your-browser). You need this also if you are signed in to the Claude app, because LimitBell asks Claude Code. Use the account that has your paid plan. A login with an API key (a key for programmers, paid by use) has no plan limits |
| **… The account from the last sign-in probably has no paid plan. If it has one, its login may have expired. Then sign in again.** | Claude Code remembers an account, but it is not signed in. This is normal for a free account, because Claude Code needs a paid plan. Click **Plan has no limits**, or sign in with another account. If you pay for a plan, click **Sign in…** again |
| **This needs a paid Claude plan. A free account cannot sign in here.** | This is not an error. You see it before and during a Claude sign-in. If your account is free, click **Plan has no limits**. This also ends a sign-in that is waiting. You can change it back in **Settings > Accounts > Limits on this plan** |
| **Codex … is not signed in with a ChatGPT account.** | Click **Sign in…** below the message. See [Sign in with your browser](#sign-in-with-your-browser). A login with an API key has no plan limits |
| **Finish the sign-in in your browser.** | LimitBell waits for you. If you closed the page, or the browser has the wrong account, click **Copy link** and open the link in a private window. **Copy link** stays gray if the tool gives no link that LimitBell trusts. If nothing happens with a Claude account, check that it has a paid plan. To stop, click **Cancel** |
| **The sign-in did not work. Claude Code says: …** (or **Codex**) | The text comes from the tool. Click **Sign in…** to try again, or use the command in the message. See [How to use Terminal](#how-to-use-terminal) |
| **The sign-in took longer than 10 minutes.** | LimitBell has stopped it. Click **Sign in…** to try again |
| **Claude Code … reported no limits just now. LimitBell will try again.** | You are signed in, but no numbers came. Wait. LimitBell asks again by itself, or when you open the panel |
| **Codex … reported no limits for this account.** | Codex answered without limits. Check that you signed in with your ChatGPT account. If your plan has no limits, choose **No limits** in **Settings > Accounts** |
| **Codex … is too old for LimitBell. Update Codex.** (or **Claude Code**) | This version cannot tell its limits yet. Update it. See [Update the tool](#update-the-tool) |
| **Codex … needs Node.js, and LimitBell did not find it. …** (or **Claude Code**) | You installed the tool with npm. It needs the program Node.js, and that is not in one of the usual places. The easiest way is to install the ChatGPT app for Codex, or to install Claude Code with [Anthropic's installer](https://code.claude.com/docs/en/setup) |
| **Codex … did not answer within … seconds. Check your internet connection. If that is fine, update Codex.** (or **Claude Code**) | LimitBell asks again by itself. If it stays, start the tool once in Terminal to see if it works |
| **Codex … stopped: …** (or **Claude Code**) | The text after the colon comes from the tool. Often the installation is damaged. Update it, or install it again. See [Update the tool](#update-the-tool) |
| **Codex … answered: …** (or **Claude Code**) | The tool works, but it could not get the limits. The text after the colon comes from the tool, for example about the internet connection. LimitBell tries again |
| **Codex … sent an answer that LimitBell does not understand.** (or **Claude Code**) | The tool has probably changed. Look for a new version of LimitBell. Until then, you can [set the times yourself](#i-cannot-find-adjust). For Claude, you can also connect the [status line](#optional-the-claude-status-line) |
| **If this stays, you can set the times yourself. First turn off “Read usage automatically” in Settings > Accounts.** | The last numbers are more than a day old, and the message above it tells why. Fix that problem, or see [I cannot find Adjust](#i-cannot-find-adjust) |
| **The folder … does not exist.** | The login folder is missing. Sign in again to make it, or choose another folder in **Settings > Accounts** |
| **“…” is the data folder of a desktop app. LimitBell cannot read a login there. The right folder is …** | Click **Default** in **Settings > Accounts**. For Codex and ChatGPT, the right folder is `~/.codex`, also if you use only the ChatGPT app |
| **This account has no login of its own yet. It would only repeat the numbers of “…”.** | Two accounts use the same folder. Click **Sign in…** and sign in with the other account. LimitBell makes a new folder for it. See [section 8](#8-several-accounts-at-one-provider). If this plan has no limits, click **Plan has no limits** |
| **No limits on this plan.** | You chose **No limits** in Settings, or clicked **Plan has no limits** |
| **This plan reports no limits.** | The tool answered, and your plan has no limits to show |
| **Old data, updated … ago**, or an orange triangle | The numbers are more than 30 minutes old. Open the panel to ask again. If it stays, look for another message on the card |
| **Claude Code's settings.json is not valid JSON. LimitBell did not change it.** | This can come after you click **Connect** or **Disconnect**. The settings file of Claude Code has an error in its text. Correct the file, or ask someone technical |
| **Add an account to see its limits.** | You removed all accounts. Click **Add account** |

At **…** after the name of the tool, you see its version and its place on your Mac. If you have several copies of a tool, LimitBell tries them one after the other and keeps the one that works. The message is then about the copy that came closest.

LimitBell hides everything in the text of a tool that looks like a password, a key or an email address.

If you see another message, it comes from macOS. Start the tool once in Terminal to check that it works.

### Update the tool

Use the way in which you installed it. If you do not know, look at the place in the message.

| Place | What to do |
| --- | --- |
| `/Applications/ChatGPT.app/…` | Open the ChatGPT app and update it |
| `/opt/homebrew/bin/…` or `/usr/local/bin/…` | Run `brew upgrade codex` or `brew upgrade claude-code`. If Homebrew does not know it, you installed it with npm |
| `~/.local/bin/claude` | Run `claude update` |
| `~/.local/bin/codex` | Install it again with [OpenAI's guide](https://learn.chatgpt.com/docs/codex/cli) |
| A folder with `npm`, `nvm`, `fnm`, `asdf`, `mise` or `node` in its name | Run `npm install -g @openai/codex@latest` or `npm install -g @anthropic-ai/claude-code@latest` |

### Messages about reset times

| Message | What it means and what to do |
| --- | --- |
| **Reset time not set**, or **not set** | LimitBell does not know the time. Set it with **Adjust**. If LimitBell reads this account by itself, you can also wait for the first answer |
| **Starts with your next message**, or **ready** | No 5-hour or weekly period is running now. The next one starts when you use the service |
| **Reset** and a time in the past, or **reset** | This limit has reset. LimitBell waits for new numbers. If you set a 5-hour time yourself, set the next one |

### Messages about alarms

| Message | What it means and what to do |
| --- | --- |
| **This alarm cannot ring yet, because the reset time is not known. Click Adjust to set it.** | Set the time with **Adjust**, or wait until the provider reports it |
| **The alarm is ready. It gets its time when the next window starts.** | Nothing to do. *Window* here means the next 5-hour or weekly period |
| **That time has passed for this reset. The alarm waits for the next one.** | For example, you chose 60 minutes before, but only 20 minutes are left. Choose a shorter time, or wait for the next reset |
| **40% is already reached. It rings in the next period.** | You have already used that much, or this usage alarm has already rung. It rings again after the next reset |
| **Notifications are off. Alarms open a LimitBell window instead, and only while LimitBell is running.** | Alarms still work, but keep LimitBell open. You can click **Notification settings** and allow LimitBell there. macOS can refuse this for the current version. See [section 11](#11-known-limits-of-the-app) |

### Messages in Settings

| Message | What it means and what to do |
| --- | --- |
| **“…” already uses this login. Sign in with the other account. …** | Another account uses this folder. This is normal for a new second account. Click **Sign in…**, and LimitBell makes a new folder for it. Or run the command below the button in Terminal, and then choose the new folder |
| **Sign in with another account?** | The new account replaces the login in this folder, also for the tool in Terminal and for the Code part of the Claude app or the ChatGPT app. If you want to keep both accounts, click **Cancel** and add a second account |
| **This folder does not work** | You chose the data folder of a desktop app. LimitBell keeps the old folder, and the message names it. For Codex and ChatGPT, `~/.codex` is right, also if you use only the ChatGPT app. For a second login, click **Sign in…**, or choose the folder that you made in Terminal |
| Status line: **Not connected** | Normal. The status line is optional |
| Status line: **Connected** | The status line is set up. If your plan supports it, new numbers also come after each reply in Terminal |
| Status line: **Folder not found** | The login folder does not exist. Sign in first, or choose another folder |
| Status line: **settings.json is not valid** | The settings file of Claude Code has an error in its text. LimitBell does not touch it. Correct the file, or ask someone technical |
| **Claude Code's settings.json is not valid JSON. LimitBell did not change it.** | The same problem as above |
| **You already have a status line. LimitBell keeps it: …** | Information only. Your own status line keeps working if you connect |
| **“disableAllHooks” is on in these Claude Code settings. It also turns off the status line, so no usage arrives.** | The status line cannot work with this Claude Code setting. The normal way to get numbers still works. Turn the setting off, or click **Disconnect** next to **Status line (optional)** |
| Tasks: **settings.json is not valid** or **hooks.json is not valid** | This file of Claude Code or Codex has an error in its text, or its hooks have an unusual form. LimitBell does not touch it. Correct the file, or ask someone technical |
| Tasks: no messages about tasks in the Claude app or the ChatGPT app | These apps use the normal folder. Open **Settings > Tasks** and click **Connect** in the row with `~/.claude` or `~/.codex`. See [Which rows to connect](#which-rows-to-connect) |
| Tasks: **Waiting for the first task** | No Codex task has reached LimitBell yet. Allow the hooks in Codex. See [Allow the hooks in Codex](#allow-the-hooks-in-codex) |
| **“disableAllHooks” is on in this file. So Claude Code does not tell LimitBell anything.** | LimitBell cannot see Claude tasks with this Claude Code setting. Turn the setting off, or click **Disconnect** |
| **Allow LimitBell in System Settings > General > Login Items.** | macOS needs your permission for **Open at login**. Turn LimitBell on there |
| **LimitBell shows no bars and rings no reset or usage alarms for this account.** | You chose **No limits** for this account |
| **Google offers no official way for other apps to read Gemini usage…** | Set the Gemini times with **Adjust** in the panel |
| **Set the reset times with Adjust in the panel. Alarms work as usual.** | You turned off **Read usage automatically**. See [Set a reset time yourself](#set-a-reset-time-yourself) |
| **No account selected** | Click an account in the list, or **Add account** |
| **LimitBell forgets its times and alarms. Your account at … does not change.** | LimitBell asks this before it removes an account. Click **Remove** if you are sure |

### The status line row is missing

The row **Status line (optional)** is only for Claude accounts. LimitBell hides it when it does not read the usage by itself. The status line can still be connected then. To see the row again:

1. Open **Settings > Accounts** and select the Claude account.
2. If **Limits on this plan** is set to **No limits**, choose the first option in that list.
3. Turn on **Read usage automatically**.

The row appears, and you can click **Disconnect**. After that, you can change the settings back.

### I cannot find Adjust

The **Adjust** button is only on limits without real numbers. If LimitBell has numbers from the provider, it already knows the reset time, and you do not have to set it. If the numbers have stopped and you want to set the times yourself:

1. Open **Settings > Accounts** and select the account.
2. Turn off **Read usage automatically**.
3. Click the bell and open the card. Each limit now has **Adjust**.

The card then shows no percentages, and its usage alarms do not ring. When you turn **Read usage automatically** on again, the times from the provider count again.

### The tool is installed, but LimitBell does not find it

LimitBell looks only in the usual places. To see where your tool is, run one of these in Terminal:

```bash
which claude
```

```bash
which codex
```

LimitBell looks in these places for both tools:

- `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` and `/opt/local/bin`
- the folders of npm, bun, Volta, pnpm, Yarn, nvm, fnm, asdf, nodenv, n and mise in your home folder, if you did not move them
- for Claude Code also `~/.claude/local`
- for Codex also the folder of OpenAI's installer in `~/.codex`, and the ChatGPT app or a Codex app in one of the two Applications folders

If your tool is somewhere else, install it again with the normal installer of the provider.

### Questions

**I opened LimitBell, but nothing happens.**
Look for the bell at the top right of the screen. The app has no window of its own. If your menu bar is full, macOS can hide the bell. Quit some other menu bar apps, and look again.

**I see the bell, but no number.**
Open the panel and read the card. Other reasons: the limit has just reset, **Show** is set to **Icon only**, or **Show in the menu bar** is off for the account. It is off for every account that you add later. See [Choose the accounts in the menu bar](#choose-the-accounts-in-the-menu-bar).

**Does LimitBell use up my limit?**
No. It sends no message to Claude or ChatGPT. It only asks for the numbers.

**The number is different from the one at my provider.**
The number can be about a minute old. Open the panel to ask again. Also check that the tool uses the same login. In Claude Code, type `/usage` to compare. For ChatGPT, look in **Settings > Usage**. That page can show how much is *left*, but LimitBell shows how much is *used*.

**My alarm did not ring.**
Check that LimitBell was running, and that the Mac was awake and not muted. If the Mac slept, LimitBell rings after it wakes up, but only if the alarm is less than one hour late. If it is later, the panel shows it as **Missed**. A [usage alarm](#add-a-usage-alarm) can come about a minute late, and it rings only once until the next reset.

**My accounts and alarms are gone.**
This can happen if LimitBell cannot read its saved settings, for example after you go back to an older version. It then starts with new settings, but it first keeps a copy of the old ones. The panel shows the message "LimitBell could not read your settings" until you click **OK**. Click **Show the copy** to see the copy in Finder. If you already clicked **OK**, open Finder, press Shift-Command-G, paste `~/Library/Application Support/LimitBell`, and press Return. Look for a file with the name `unreadable-settings` and a date. If there is no **Show the copy** button and no such file, the old settings are kept inside the app's preferences. LimitBell does not load the copy by itself. Your alarm names and times are in it, so do not delete it, and ask the person who gave you LimitBell for help.

**Can I turn off the automatic reading?**
Yes. Turn off **Read usage automatically** in **Settings > Accounts**, and [set the times yourself](#set-a-reset-time-yourself) with **Adjust**.

**Can other people see my numbers?**
LimitBell does not send them to anyone.

## 11. Known limits of the app

- **It depends on other tools.** An update of Claude Code or Codex can stop the numbers until LimitBell is updated.
- **Gemini is manual.** You set the times, and there is no percentage.
- **Notifications may not work.** This version is not signed with an Apple developer account. In a test, macOS refused notifications for it. Alarms then open a LimitBell window, and ring only while the app is running. A proper signature probably fixes this, but that is not confirmed.
- **Banners are drawn by LimitBell.** This has the same reason. If macOS permits notifications one day, LimitBell uses them by itself, and you do not have to change a setting.
- **A sleeping Mac does not ring.** If notifications are off and an alarm is more than one hour late, it does not ring. The panel shows it as **Missed**.
- **macOS blocks a downloaded copy the first time.** See [Install LimitBell](#install-limitbell).
- **There is no automatic update.** You replace the app yourself.
- **The backup for Claude does not work for every plan.** See [the Claude status line](#optional-the-claude-status-line).
- **Tasks can be missed.** A task that sends no news for 12 hours does not count any more. If Claude Code or Codex is stopped by force, you get no message about its task.
- **Codex tasks can end late.** If Codex closes one of its agents before the agent is done, it does not tell. LimitBell then waits up to one hour for this agent.
- **Codex tasks were tested only with a stand-in for the AI,** not with a real account.
- **The Claude desktop app is not enough.** LimitBell cannot use its login.
- **The sign-in with the button was tested with real Claude accounts, but not with a real Codex or ChatGPT account.** If it does not work, use the command for Terminal.
- **Not everything was tested with real accounts.** Plans with only a weekly limit and free plans were tested with sample data only.

## 12. For developers

This part is for people who want to build or change the app. LimitBell is written in Swift. It uses no other packages.

LimitBell runs all day, so it must need little memory. The running program uses only AppKit, and it draws its controls itself. SwiftUI and most controls of macOS keep several megabytes until an app ends. Do not import SwiftUI in `LimitBell/` or `Core/`. The Settings window uses SwiftUI, but it is a program of its own inside the app (`LimitBellSettings`). It ends when you close the window, and its memory is free again.

LimitBell also sleeps as much as possible. It wakes up once a minute, at the time of the next alarm, and when a tool writes a file.

### Build

You need Xcode. The last build was made with Xcode 27.3. The project uses Swift 6.2 settings, so use Xcode 26 or later. Run all commands in the project folder.

To work on the app, open `LimitBell.xcodeproj` in Xcode and press Run. Quit your installed copy first, because both use the same settings.

To build the finished app, quit LimitBell if it runs from the build folder, and then:

```bash
xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -configuration Release -derivedDataPath build/Release build
```

The app is then `build/Release/Build/Products/Release/LimitBell.app`. It runs on Apple silicon and on Intel.

### Test

```bash
xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -derivedDataPath build/Tests test
```

There are 158 tests in 20 groups. They use small stand-in scripts and temporary folders, never your real tools or settings.

### Make the DMG

1. If the app has changed, give it a new version: change `MARKETING_VERSION` (now 1.1) in the build settings.
2. Build the finished app, as shown above.
3. Make the DMG. It has the app and a shortcut to Applications:

   ```bash
   folder=$(mktemp -d) && ditto --norsrc --noextattr build/Release/Build/Products/Release/LimitBell.app "$folder/LimitBell.app" && ln -s /Applications "$folder/Applications" && hdiutil create -volname LimitBell -srcfolder "$folder" -fs HFS+ -format UDZO -ov build/LimitBell.dmg
   ```

4. Publish it as a release on GitHub, with the version as the tag. The file name must stay `LimitBell.dmg`:

   ```bash
   gh release create v1.2 build/LimitBell.dmg --title "LimitBell 1.2" --generate-notes
   ```

   If you send the DMG yourself instead, send this guide too, because the DMG contains only the app. See the next part.

### Share this guide

On most Macs, `README.md` opens as plain text without pictures. Do not send only this file. Choose one of these ways:

- **One web page (best for most people).** This makes one file with the pictures inside. It opens in every browser. You need the free tool [pandoc](https://pandoc.org/installing.html). Run this in the project folder, and send `LimitBell-guide.html`:

  ```bash
  pandoc README.md -f gfm -s --embed-resources --metadata pagetitle="LimitBell" -o ~/Desktop/LimitBell-guide.html
  ```

- **The files.** Send `README.md` and the `docs` folder together, or the pictures are missing. The reader opens `README.md` in an app that can show Markdown (the format of this file). In the free app [Visual Studio Code](https://code.visualstudio.com/docs/languages/markdown), press Shift-Command-V to see it with pictures.

### Code layout

Xcode finds new files in these folders by itself.

| File | What it does |
| --- | --- |
| **`Core/`** | **The logic, without any screens. The tests cover this folder** |
| `Accounts.swift` | Providers, accounts and preferences, accounts that share a folder, and which reset time counts: the reported one, or the one set by hand |
| `Usage.swift` | The two limits, usage numbers, merging of reports, and time formats |
| `Alarms.swift` | Reset alarms, own alarms, times set by hand, and the alarm plan |
| `UsageAlarms.swift` | Usage alarms: the percentages, how far the usage has come in this period, and when an alarm rings |
| `ActiveAlarms.swift` | The alarms that ring now, the snoozed and missed ones, and what Stop and Snooze do |
| `ToolSchedule.swift` | When to ask a tool again, also after failures, and when to show the message |
| `ToolProcess.swift` | Runs a command-line tool and exchanges lines of JSON with it. Finds out why it failed |
| `ToolPlaces.swift` | Where the tools and Node.js can be. LimitBell never starts your shell to find them |
| `ToolTurns.swift` | Asks several copies of a tool one after the other, remembers the one that works, and writes the message. All together have 30 seconds |
| `ClaudeReader.swift` | Sends the `get_usage` request to Claude Code. Runs without hooks, MCP servers and skills, and saves no session |
| `CodexReader.swift` | Sends `account/rateLimits/read` to `codex app-server` |
| `StatusLineBridge.swift` | Connects and disconnects the Claude Code status line. Contains the script for it |
| `TaskHooks.swift` | Adds the hooks for the tasks of Claude Code and Codex and removes them. Contains the scripts for them. Codex asks the user again if a hook changes, so its commands and their order must stay the same |
| `SignIn.swift` | Runs the sign-in command of the tool, finds the link for **Copy link**, and ends the tool. Contains the small helper that opens the browser |
| `ToolSettingsFile.swift` | Reads and writes the `settings.json` of Claude Code and the `hooks.json` of Codex, with a backup |
| `TaskWatch.swift` | Which tasks work, wait or are done, and when to show a banner or ring |
| `AlarmSounds.swift` | The sounds to choose from |
| `SettingsLink.swift` | The messages between LimitBell and its Settings window, and what the window can change |
| `CheckTools.swift` | Debug builds only: tools for the checks and pictures |
| **`LimitBell/`** | **The app, without SwiftUI** |
| `LimitBellApp.swift` | Start of the app |
| `AppStore.swift` | Holds the state, asks the tools, plans and rings the alarms |
| `Clock.swift` | Waits for the next moment at which something can happen, and tells when a file changes |
| `Ringer.swift` | Plays the sound of an alarm |
| `MenuBarItem.swift` | The item in the menu bar, and the window of the panel. The window exists only while it is open |
| `PanelView.swift`, `UsageLevelsEditor.swift` | What the panel shows |
| `Parts.swift` | Colours, text, rows and columns for the panel and the small windows. They draw themselves again when something changes |
| `Controls.swift` | Buttons, switches, menus, and fields for numbers, text and dates |
| `SettingsWindow.swift` | Starts the Settings program and exchanges messages with it |
| `NotificationScheduler.swift` | Gives planned alarms to macOS |
| `AlarmWindow.swift` | The window that replaces a notification |
| `BannerWindow.swift` | The silent banner that replaces a notification without sound |
| `DebugModes.swift`, `Snapshots.swift`, `InputCheck.swift`, `UsageAlarmCheck.swift`, `AdjustCheck.swift`, `TaskCheck.swift`, `SignInCheck.swift` | Debug builds only: pictures with sample data, and checks of the text and number fields, undo, usage alarms, the **Adjust** button, tasks, the sign-in, and the buttons of ringing alarms |
| **`Settings/`** | **The Settings window: a program of its own, with SwiftUI. It saves nothing itself** |
| `SettingsApp.swift` | The window, its pages and its menus |
| `SettingsStore.swift` | What LimitBell has sent, and what the user has changed |
| `SettingsView.swift`, `NumberField.swift` | The pages |
| `SettingsCheck.swift` | Debug builds only: pictures and checks of the pages |
| **`LimitBellTests/`** | **The tests** |

The status line script stores only the `rate_limits` part of what Claude Code sends to it. Claude Code documents this method on its [status line page](https://code.claude.com/docs/en/statusline). The hooks are documented too, for [Claude Code](https://code.claude.com/docs/en/hooks) and for [Codex](https://learn.chatgpt.com/docs/hooks).

### Debug arguments

These work only in a Debug build. Make one first:

```bash
xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -configuration Debug -derivedDataPath build/Debug build
```

Each argument needs a full path. The app does its work, writes the result, and closes.

| Argument | What it does |
| --- | --- |
| `-snapshots <folder>` | Draws the screens as pictures, with sample data only. The folder must exist. `result.txt` comes last and shows the results of some checks |
| `-toolCheck <file>` | Asks the real Claude Code and Codex tools once, and writes the answers. The file then contains your real numbers |
| `-notificationCheck <file>` | Asks macOS for permission to show notifications, waits 12 seconds, and writes the answer |

For example, to make new pictures:

```bash
mkdir -p ~/Desktop/limitbell-pictures && open -n -g build/Debug/Build/Products/Debug/LimitBell.app --args -snapshots ~/Desktop/limitbell-pictures
```

Look at each picture before you share it. `settings-claude.png` and `usage-settings.png` show the path of a temporary folder, and `panel.png`, `alarm-form-long.png` and `usage-alarms-snoozed.png` are longer than the panel, so their end is cut off. The pictures in `docs/images/` are:

| In `docs/images/` | Made as |
| --- | --- |
| `panel-one-account.png` | `panel-one.png` |
| `panel-several-accounts.png` | `panel-several.png` |
| `gemini-adjust.png` | `panel-gemini.png` |
| `adjust-reset-time.png` | `editors.png` |
| `usage-alarms.png` | `usage-alarms-five.png` |
| `usage-alarm-window.png` | `usage-alarm-window.png` |
| `own-alarm.png` | `alarm-form-short.png` |
| `alarm-window.png` | `alarm-window-short.png` |
| `settings-accounts.png` | `settings-codex.png` |
| `settings-general.png` | `settings-general.png` |

`docs/icon-1024.png` is the icon in full size. The app contains only the sizes up to 512 pixels, so that it stays small.

### Signing

The project signs the app only for local use ("Sign to Run Locally"). This is why macOS warns about a downloaded copy.

To try notifications with a real signature, select the LimitBell target in Xcode, open **Signing & Capabilities**, and choose your team. This was not tried yet.

### Notarizing

*Notarizing* means that Apple checks the app and confirms it. A notarized app opens without the **Open Anyway** steps. You need a paid Apple Developer account. This was not tried for LimitBell yet. In short:

1. Choose your team under **Signing & Capabilities**.
2. Add the **Hardened Runtime** capability. Apple requires it, and this project does not have it yet.
3. In Xcode, choose **Product > Archive**.
4. In the window that opens, click **Distribute App** and choose **Direct Distribution**.
5. When Apple has finished, export the app and make the DMG from the exported app.

Apple describes the details in [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
