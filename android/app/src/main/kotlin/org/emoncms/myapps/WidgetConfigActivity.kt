package org.emoncms.myapps

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.View
import android.view.ViewGroup
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.ProgressBar
import android.widget.RadioButton
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import java.util.concurrent.Executors

/**
 * Configuration activity launched when placing or reconfiguring either the
 * Single-Feed or Multi-Feed Emoncms Android home screen widget.
 */
class WidgetConfigActivity : Activity() {
    private var appWidgetId: Int = AppWidgetManager.INVALID_APPWIDGET_ID
    private var isMultiMode: Boolean = false

    private var accounts: List<WidgetAccount> = emptyList()
    private var selectedAccount: WidgetAccount? = null
    private var allFeeds: List<WidgetFeed> = emptyList()
    private var filteredFeeds: List<WidgetFeed> = emptyList()
    private val selectedFeedIds = linkedSetOf<Int>()

    private lateinit var tvTitle: TextView
    private lateinit var tvSubtitle: TextView
    private lateinit var accountRow: LinearLayout
    private lateinit var spinnerAccounts: Spinner
    private lateinit var etLabel: EditText
    private lateinit var etSearch: EditText
    private lateinit var progressBar: ProgressBar
    private lateinit var tvEmpty: TextView
    private lateinit var btnOpenApp: Button
    private lateinit var listFeeds: ListView
    private lateinit var btnCancel: Button
    private lateinit var btnSave: Button

    private val executor = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        setContentView(R.layout.activity_widget_config)

        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID

        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val info = AppWidgetManager.getInstance(this).getAppWidgetInfo(appWidgetId)
        val provider = info?.provider
        val validProvider = provider != null &&
            provider.packageName == packageName &&
            (provider.className == SingleFeedWidgetProvider::class.java.name ||
                provider.className == MultiFeedWidgetProvider::class.java.name)
        if (!validProvider) {
            finish()
            return
        }
        isMultiMode = provider.className == MultiFeedWidgetProvider::class.java.name

        tvTitle = findViewById(R.id.tv_config_title)
        tvSubtitle = findViewById(R.id.tv_config_subtitle)
        accountRow = findViewById(R.id.row_account_picker)
        spinnerAccounts = findViewById(R.id.spinner_accounts)
        etLabel = findViewById(R.id.et_widget_label)
        etSearch = findViewById(R.id.et_feed_search)
        progressBar = findViewById(R.id.progress_feeds)
        tvEmpty = findViewById(R.id.tv_empty_state)
        btnOpenApp = findViewById(R.id.btn_open_app)
        listFeeds = findViewById(R.id.list_feeds)
        btnCancel = findViewById(R.id.btn_cancel)
        btnSave = findViewById(R.id.btn_save)

        if (isMultiMode) {
            tvTitle.text = "Multi-Feed Summary Widget"
            tvSubtitle.text = "Select 1 to ${MultiFeedWidgetProvider.MAX_FEEDS} feeds to show on your home screen"
            etLabel.hint = "Widget title (e.g. Home Energy)"
        } else {
            tvTitle.text = "Single Feed Widget"
            tvSubtitle.text = "Select a feed to show live on your home screen"
            etLabel.hint = "Optional label (defaults to feed name)"
        }

        // Pre-populate if reconfiguring an existing widget.
        var initialAccountId: String? = null
        if (isMultiMode) {
            EmoncmsWidgetStore.loadMultiConfig(this, appWidgetId)?.let { existing ->
                initialAccountId = existing.accountId
                etLabel.setText(existing.title)
                existing.feeds.forEach { selectedFeedIds.add(it.id) }
            }
        } else {
            EmoncmsWidgetStore.loadSingleConfig(this, appWidgetId)?.let { existing ->
                initialAccountId = existing.accountId
                if (existing.label != existing.feedName) {
                    etLabel.setText(existing.label)
                }
                if (existing.feedId > 0) {
                    selectedFeedIds.add(existing.feedId)
                }
            }
        }

        btnCancel.setOnClickListener { finish() }
        btnSave.setOnClickListener { saveAndFinish() }
        btnOpenApp.setOnClickListener {
            startActivity(
                Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
            )
            finish()
        }

        etSearch.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                applyFilter()
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        accounts = EmoncmsWidgetStore.loadFlutterAccounts(this)
        if (accounts.isEmpty()) {
            accountRow.visibility = View.GONE
            etLabel.visibility = View.GONE
            etSearch.visibility = View.GONE
            listFeeds.visibility = View.GONE
            tvEmpty.visibility = View.VISIBLE
            tvEmpty.text = "No Emoncms account configured yet.\nOpen the Emoncms app first to sign in."
            btnOpenApp.visibility = View.VISIBLE
            btnSave.isEnabled = false
            return
        }

        val initialIndex = accounts.indexOfFirst { it.id == initialAccountId }.coerceAtLeast(0)
        selectedAccount = accounts[initialIndex]

        if (accounts.size > 1) {
            accountRow.visibility = View.VISIBLE
            val accountAdapter = ArrayAdapter(
                this,
                android.R.layout.simple_spinner_item,
                accounts.map { "${it.name} (${it.normalizedHost})" },
            ).apply {
                setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
            }
            spinnerAccounts.adapter = accountAdapter
            spinnerAccounts.setSelection(initialIndex)
            spinnerAccounts.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
                    val chosen = accounts[position]
                    if (chosen.id != selectedAccount?.id) {
                        selectedAccount = chosen
                        selectedFeedIds.clear()
                        loadFeedsForSelectedAccount()
                    }
                }
                override fun onNothingSelected(parent: AdapterView<*>?) {}
            }
        } else {
            accountRow.visibility = View.GONE
        }

        updateSaveButton()
        loadFeedsForSelectedAccount()
    }

    private fun loadFeedsForSelectedAccount() {
        val account = selectedAccount ?: return
        progressBar.visibility = View.VISIBLE
        tvEmpty.visibility = View.GONE
        listFeeds.visibility = View.GONE

        executor.execute {
            try {
                val feeds = EmoncmsWidgetApi.fetchFeeds(account.baseUrl, account.apiKey)
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    progressBar.visibility = View.GONE
                    allFeeds = feeds
                    if (feeds.isEmpty()) {
                        tvEmpty.visibility = View.VISIBLE
                        tvEmpty.text = "No feeds found for ${account.name}."
                    } else {
                        listFeeds.visibility = View.VISIBLE
                        applyFilter()
                    }
                    updateSaveButton()
                }
            } catch (e: Exception) {
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    progressBar.visibility = View.GONE
                    tvEmpty.visibility = View.VISIBLE
                    val safeDetail = when (e) {
                        is WidgetApiException -> e.message ?: "Request failed"
                        is IllegalStateException -> e.message ?: "Request failed"
                        else -> "Check server address, HTTPS settings, and network connection."
                    }
                    tvEmpty.text = "Could not load feeds from ${account.normalizedHost}:\n$safeDetail"
                }
            }
        }
    }

    private fun applyFilter() {
        val q = etSearch.text.toString().trim().lowercase()
        filteredFeeds = if (q.isEmpty()) {
            allFeeds
        } else {
            allFeeds.filter { f ->
                f.name.lowercase().contains(q) ||
                    f.tag.lowercase().contains(q) ||
                    f.id.toString().contains(q)
            }
        }

        listFeeds.adapter = object : ArrayAdapter<WidgetFeed>(this, 0, filteredFeeds) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val row = convertView ?: layoutInflater.inflate(
                    R.layout.item_widget_feed_choice,
                    parent,
                    false,
                )
                val feed = filteredFeeds[position]
                val cb = row.findViewById<CheckBox>(R.id.cb_select)
                val rb = row.findViewById<RadioButton>(R.id.rb_select)
                val tvName = row.findViewById<TextView>(R.id.tv_item_name)
                val tvMeta = row.findViewById<TextView>(R.id.tv_item_meta)
                val tvVal = row.findViewById<TextView>(R.id.tv_item_value)

                val checked = selectedFeedIds.contains(feed.id)
                if (isMultiMode) {
                    cb.visibility = View.VISIBLE
                    rb.visibility = View.GONE
                    cb.isChecked = checked
                } else {
                    cb.visibility = View.GONE
                    rb.visibility = View.VISIBLE
                    rb.isChecked = checked
                }

                tvName.text = feed.name
                val tagText = if (feed.tag.isBlank()) "Untagged" else feed.tag
                tvMeta.text = "$tagText • #${feed.id}"
                tvVal.text = EmoncmsWidgetStore.formatValue(feed.value, feed.unit)

                row.setOnClickListener {
                    if (isMultiMode) {
                        if (selectedFeedIds.contains(feed.id)) {
                            selectedFeedIds.remove(feed.id)
                        } else if (selectedFeedIds.size >= MultiFeedWidgetProvider.MAX_FEEDS) {
                            Toast.makeText(
                                this@WidgetConfigActivity,
                                "Maximum ${MultiFeedWidgetProvider.MAX_FEEDS} feeds per widget",
                                Toast.LENGTH_SHORT,
                            ).show()
                        } else {
                            selectedFeedIds.add(feed.id)
                        }
                    } else {
                        selectedFeedIds.clear()
                        selectedFeedIds.add(feed.id)
                    }
                    notifyDataSetChanged()
                    updateSaveButton()
                }
                return row
            }
        }
    }

    private fun updateSaveButton() {
        val count = selectedFeedIds.size
        btnSave.isEnabled = count > 0
        btnSave.text = if (isMultiMode) {
            if (count == 0) "Add Widget" else "Add Widget ($count)"
        } else {
            "Add Widget"
        }
    }

    private fun saveAndFinish() {
        val account = selectedAccount ?: return
        val feedById = allFeeds.associateBy { it.id }
        val chosenFeeds = selectedFeedIds.mapNotNull { feedById[it] }
        if (chosenFeeds.isEmpty()) return

        val manager = AppWidgetManager.getInstance(this)
        val now = System.currentTimeMillis()

        if (isMultiMode) {
            val enteredTitle = etLabel.text.toString().trim()
            val config = MultiFeedWidgetConfig(
                appWidgetId = appWidgetId,
                accountId = account.id,
                accountName = account.name,
                title = enteredTitle.ifBlank { account.name },
                feeds = chosenFeeds.take(MultiFeedWidgetProvider.MAX_FEEDS),
                lastUpdatedMs = now,
            )
            EmoncmsWidgetStore.saveMultiConfig(this, config)
            MultiFeedWidgetProvider.updateWidgetViews(this, manager, appWidgetId, config)
        } else {
            val feed = chosenFeeds.first()
            val enteredLabel = etLabel.text.toString().trim()
            val config = SingleFeedWidgetConfig(
                appWidgetId = appWidgetId,
                accountId = account.id,
                accountName = account.name,
                feedId = feed.id,
                feedName = feed.name,
                feedUnit = feed.unit,
                label = enteredLabel.ifBlank { feed.name },
                lastValue = feed.value,
                lastUpdatedMs = now,
            )
            EmoncmsWidgetStore.saveSingleConfig(this, config)
            SingleFeedWidgetProvider.updateWidgetViews(this, manager, appWidgetId, config)
        }

        setResult(
            RESULT_OK,
            Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId),
        )
        finish()
    }
}
