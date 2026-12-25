// Exercise one running CheckThat session. The Lua test checks the result after Resume.
const { chromium } = require('playwright')
const fs = require('node:fs')
const path = require('node:path')

async function run(url, screenshots) {
  const target = new URL(url)
  if (target.protocol !== 'http:' || target.hostname !== '127.0.0.1') {
    throw Error('Expected the local CheckThat URL')
  }
  const browser = await chromium.launch()
  try {
    const page = await browser.newPage({ viewport: { width: 1600, height: 960 } })
    await page.goto(url)
    const scene = page.locator('#scene')
    async function capture(name) {
      if (!screenshots) return
      fs.mkdirSync(screenshots, { recursive: true, mode: 0o700 })
      const bytes = await page.screenshot({ animations: 'disabled' })
      fs.writeFileSync(path.join(screenshots, name + '.png'), bytes, { mode: 0o600, flag: 'wx' })
    }
    const idle = async () => {
      await page.evaluate(() => window.ctView.idle())
      const error = await page.locator('#error').textContent()
      if (error) throw Error(error)
    }
    // Labels on a WoW button or pooled row live in separate font regions.
    // Use their rendered positions so the client still has to hit the button.
    async function pointAt(text) {
      const label = scene.getByText(text, { exact: true })
      await label.waitFor({ state: 'visible' })
      const { x, y, width, height } = await label.boundingBox()
      await page.mouse.move(x + width / 2, y + height / 2)
      return label.evaluate(el => el.closest('[data-id]').dataset.id)
    }
    async function click(text) {
      const id = await pointAt(text)
      await page.mouse.down()
      await page.mouse.up()
      await idle()
      return id
    }

    await click('SellThat')
    await capture('today')
    await click('Buy to Resell')
    await capture('resale')
    const before = await pointAt('Item 20003')
    // mouse.wheel can return before the browser delivers the event.
    await page.evaluate(() => {
      window.wheelSteps = 0
      window.addEventListener('wheel', () => window.wheelSteps++)
    })
    for (let step = 1; step <= 5; step++) {
      await page.mouse.wheel(0, 120)
      await page.waitForFunction(n => window.wheelSteps === n, step)
      await idle()
    }
    const after = await click('Item 20007')
    if (before !== after) throw Error('Scrolling did not reuse the row label')
    await scene.getByText(/^Item 20007\s+·/).waitFor({ state: 'visible' })
    await capture('selected')
    await page.locator('#resume').click()
    await idle()
    await page.getByText('Resumed', { exact: true }).waitFor()
    console.log('Browser input complete. Check the resumed Lua test for the delayed item update.')
  } finally {
    await browser.close()
  }
}

run(process.argv[2], process.argv[3]).catch(error => {
  console.error(error.message)
  process.exitCode = 1
})
