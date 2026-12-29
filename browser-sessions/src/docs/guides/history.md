<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# What your agents did

The page "Browser" lists each page that an agent of the person opened, and a browser the ones that were opened in it. Open one to see its steps: what the agent opened, clicked and typed, when it asked the person, and what the website showed after each step. While the person has a page, nothing is recorded. A run says whether a chat or a workflow opened its page, and when it ended with a problem, or when you did not confirm, cancelled or did not answer in time. A step without a picture shows the page of the step before, and says so. A long list has "Show older pages" at its end, and `list_runs` gives `next`, which an agent passes as `before`.

An administrator sets these in **System**, **Settings**, **Browser sign-ins**. A browser can have its own choice for the first three.

- **Keep sign-ins up to date**
  - **Default:** on
  - **Use:** saves what a website changes in its sign-in while an agent uses it. Off saves it only when a person or an agent asks
- **Days to keep a sign-in**
  - **Default:** 30
  - **Use:** 1 to 365, counted from its last save. While sign-ins are kept up to date, each use starts the days again
- **Days to keep the history**
  - **Default:** 7
  - **Use:** 0 to 90. 0 keeps none, and deletes what is there
- **Pages in the history of a person**
  - **Default:** 200
  - **Use:** 10 to 5000. When there are more, the oldest ones are deleted
- **Steps of one page**
  - **Default:** 500
  - **Use:** 10 to 5000. What an agent does after these is not recorded
- **Megabytes for the pictures of a person**
  - **Default:** 200
  - **Use:** 10 to 10000. When they need more, the oldest pages are deleted. A page that is open stays, and goes on without pictures when it alone fills the space
- **Browsers of a person**
  - **Default:** 50
  - **Use:** 1 to 1000. A person with this many cannot make another one

Core of KickSide deletes what is over, with its retention service (`kickside.retention.owner`). When an account is deleted, its sign-ins and its history go with it (`kickside.lifecycle.principal_cleanup`).

## Where the pictures are

The steps of a run are rows in the database, and each picture is a file, encrypted before it is written. A file has a random name, without the person or the website. When a page looks the same as in the step before, both steps share one file.

- The files go to the folder, or to the bucket when `picture_bucket` is set. Pictures from before a bucket was set stay readable in the folder. To go back to the folder, first wait until the pictures in the bucket are over: without the parameter, the module has no access to them.
- A deleted run, browser or account takes its files with it. When the storage does not answer, the files wait on a list (`kickside_browser_loose_pictures`), and the retention service tries again each hour. A file is on this list before it is written, so a crash leaves none behind.
- When the storage does not answer during a step, the step is stored without its picture, and the log tells why.
- A backup of the database does not have the pictures. Back up the folder or the bucket, too, or accept that a restored history has none.
- Pictures of an older version of this module are in the database, and go with their run.

The settings of a browser win over these, also for a page that is open. A browser that keeps no history shows no picture and no last address.

The pages of KickSide follow the work of your own agents live. The work of another person in a shared browser shows when you open or return to the page.
