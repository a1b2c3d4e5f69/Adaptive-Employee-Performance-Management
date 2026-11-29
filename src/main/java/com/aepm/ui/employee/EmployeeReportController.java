package com.aepm.ui.employee;

import com.aepm.logic.kpi.KpiCalculationService;
import com.aepm.logic.report.ReportExportService;

import com.aepm.model.KpiResult;
import com.aepm.model.User;

import com.aepm.ui.navigation.NavigationManager;
import com.aepm.util.SessionManager;

import javafx.beans.property.SimpleDoubleProperty;
import javafx.beans.property.SimpleStringProperty;

import javafx.collections.FXCollections;
import javafx.collections.ObservableList;
import javafx.collections.transformation.FilteredList;

import javafx.concurrent.Task;
import com.aepm.util.PerformanceTimer;

import javafx.event.ActionEvent;

import javafx.fxml.FXML;
import javafx.fxml.FXMLLoader;

import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.Scene;

import javafx.scene.chart.LineChart;
import javafx.scene.chart.XYChart;

import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.Label;
import javafx.scene.control.TableCell;
import javafx.scene.control.TableColumn;
import javafx.scene.control.TableRow;
import javafx.scene.control.TableView;

import javafx.scene.layout.VBox;

import javafx.stage.FileChooser;
import javafx.stage.Modality;
import javafx.stage.Stage;

import java.io.File;

import java.net.URL;

import java.time.LocalDate;
import java.time.OffsetDateTime;

import java.time.format.DateTimeFormatter;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;


public class EmployeeReportController {

    // =========================================================
    // TOP BAR
    // =========================================================

    @FXML
    private Label topNameLabel;

    @FXML
    private Label topRoleLabel;


    // =========================================================
    // SUMMARY
    // =========================================================

    @FXML
    private Label latestKpiLabel;

    @FXML
    private Label latestStatusLabel;

    @FXML
    private Label totalEvaluationsLabel;

    @FXML
    private Label averageKpiLabel;


    // =========================================================
    // FILTER
    // =========================================================

    @FXML
    private ComboBox<String> periodFilterComboBox;


    // =========================================================
    // TABLE
    // =========================================================

    @FXML
    private TableView<KpiResult> reportTable;

    @FXML
    private TableColumn<KpiResult, String> periodColumn;

    @FXML
    private TableColumn<KpiResult, Number> productivityColumn;

    @FXML
    private TableColumn<KpiResult, Number> timelinessColumn;

    @FXML
    private TableColumn<KpiResult, Number> completionColumn;

    @FXML
    private TableColumn<KpiResult, Number> attendanceColumn;

    @FXML
    private TableColumn<KpiResult, Number> overallColumn;

    @FXML
    private TableColumn<KpiResult, String> statusColumn;


    // =========================================================
    // VIEW SECTIONS
    // =========================================================

    @FXML
    private VBox reportTableSection;

    @FXML
    private VBox trendSection;

    @FXML
    private Button reportTableButton;

    @FXML
    private Button trendButton;


    // =========================================================
    // TREND
    // =========================================================

    @FXML
    private LineChart<String, Number> kpiTrendChart;


    // =========================================================
    // MESSAGE
    // =========================================================

    @FXML
    private Label messageLabel;


    // =========================================================
    // SERVICES
    // =========================================================

    private final KpiCalculationService kpiService =
            new KpiCalculationService();


    // =========================================================
    // DATA
    // =========================================================

    private final ObservableList<KpiResult> allResults =
            FXCollections.observableArrayList();

    private FilteredList<KpiResult> filteredResults;

    private User currentEmployee;

    private boolean reportLoading;


    private static final DateTimeFormatter DATE_FORMATTER =
            DateTimeFormatter.ofPattern(
                    "dd MMM yyyy",
                    Locale.ENGLISH
            );


    // =========================================================
    // INITIALIZE
    // =========================================================

    @FXML
    public void initialize() {

        loadCurrentEmployee();

        setupTable();

        setupFilter();

        setupRowOpening();

        showReportTable();

        hideMessage();

        loadReportData();
    }


    // =========================================================
    // CURRENT EMPLOYEE
    // =========================================================

    private void loadCurrentEmployee() {

        currentEmployee =
                SessionManager.getCurrentUser();


        if (currentEmployee == null) {

            topNameLabel.setText(
                    "Employee"
            );

            topRoleLabel.setText(
                    "EMPLOYEE"
            );

            return;
        }


        String name =
                currentEmployee.getFullName();


        if (
                name == null
                        || name.isBlank()
        ) {

            name =
                    currentEmployee.getUsername();
        }


        if (
                name == null
                        || name.isBlank()
        ) {

            name =
                    "Employee";
        }


        topNameLabel.setText(
                name
        );


        String employeeNumber =
                currentEmployee.getEmployeeId();


        if (
                employeeNumber != null
                        && !employeeNumber.isBlank()
        ) {

            topRoleLabel.setText(
                    "EMPLOYEE  •  "
                            + employeeNumber
            );

        } else {

            topRoleLabel.setText(
                    "EMPLOYEE"
            );
        }
    }


    // =========================================================
    // TABLE SETUP
    // =========================================================

    private void setupTable() {

        periodColumn.setCellValueFactory(
                data ->
                        new SimpleStringProperty(
                                formatPeriod(
                                        data
                                                .getValue()
                                                .getEvaluationStartDate(),

                                        data
                                                .getValue()
                                                .getEvaluationEndDate()
                                )
                        )
        );


        productivityColumn.setCellValueFactory(
                data ->
                        new SimpleDoubleProperty(
                                data
                                        .getValue()
                                        .getProductivityScore()
                        )
        );


        timelinessColumn.setCellValueFactory(
                data ->
                        new SimpleDoubleProperty(
                                data
                                        .getValue()
                                        .getTimelinessScore()
                        )
        );


        completionColumn.setCellValueFactory(
                data ->
                        new SimpleDoubleProperty(
                                data
                                        .getValue()
                                        .getCompletionRate()
                        )
        );


        attendanceColumn.setCellValueFactory(
                data ->
                        new SimpleDoubleProperty(
                                data
                                        .getValue()
                                        .getAttendanceScore()
                        )
        );


        overallColumn.setCellValueFactory(
                data ->
                        new SimpleDoubleProperty(
                                data
                                        .getValue()
                                        .getOverallKpiScore()
                        )
        );


        statusColumn.setCellValueFactory(
                data ->
                        new SimpleStringProperty(
                                safe(
                                        data
                                                .getValue()
                                                .getPerformanceStatus()
                                )
                        )
        );


        setupPercentageColumn(
                productivityColumn
        );

        setupPercentageColumn(
                timelinessColumn
        );

        setupPercentageColumn(
                completionColumn
        );

        setupPercentageColumn(
                attendanceColumn
        );

        setupPercentageColumn(
                overallColumn
        );


        reportTable.setColumnResizePolicy(
                TableView.CONSTRAINED_RESIZE_POLICY_FLEX_LAST_COLUMN
        );
    }


    private void setupPercentageColumn(
            TableColumn<KpiResult, Number> column
    ) {

        column.setCellFactory(
                tableColumn ->
                        new TableCell<>() {

                            @Override
                            protected void updateItem(
                                    Number value,
                                    boolean empty
                            ) {

                                super.updateItem(
                                        value,
                                        empty
                                );


                                if (empty) {

                                    setText(
                                            null
                                    );

                                    return;
                                }


                                if (value == null) {

                                    setText(
                                            "-"
                                    );

                                    return;
                                }


                                setText(
                                        String.format(
                                                Locale.ENGLISH,
                                                "%.2f%%",
                                                value.doubleValue()
                                        )
                                );
                            }
                        }
        );
    }


    // =========================================================
    // FILTER
    // =========================================================

    private void setupFilter() {

        filteredResults =
                new FilteredList<>(
                        allResults,
                        result -> true
                );


        reportTable.setItems(
                filteredResults
        );


        periodFilterComboBox
                .getItems()
                .add(
                        "All Evaluation Periods"
                );


        periodFilterComboBox
                .getSelectionModel()
                .selectFirst();


        periodFilterComboBox
                .valueProperty()
                .addListener(
                        (
                                observable,
                                oldValue,
                                newValue
                        ) -> applyFilter()
                );
    }


    private void populatePeriodFilter() {

        Set<String> periods =
                new LinkedHashSet<>();


        List<KpiResult> sorted =
                new ArrayList<>(
                        allResults
                );


        sorted.sort(
                Comparator.comparing(
                        KpiResult::getEvaluationStartDate,
                        Comparator.nullsLast(
                                Comparator.reverseOrder()
                        )
                )
        );


        for (KpiResult result : sorted) {

            periods.add(
                    formatPeriod(
                            result.getEvaluationStartDate(),
                            result.getEvaluationEndDate()
                    )
            );
        }


        periodFilterComboBox
                .getItems()
                .setAll(
                        "All Evaluation Periods"
                );


        periodFilterComboBox
                .getItems()
                .addAll(
                        periods
                );


        periodFilterComboBox
                .getSelectionModel()
                .selectFirst();
    }


    private void applyFilter() {

    long performanceStart =
            PerformanceTimer.start();


    String selectedPeriod =
            periodFilterComboBox.getValue();


    filteredResults.setPredicate(
            result -> {

                if (result == null) {
                    return false;
                }


                if (
                        selectedPeriod == null
                                || "All Evaluation Periods"
                                .equals(
                                        selectedPeriod
                                )
                ) {

                    return true;
                }


                String resultPeriod =
                        formatPeriod(
                                result.getEvaluationStartDate(),
                                result.getEvaluationEndDate()
                        );


                return selectedPeriod
                        .equals(
                                resultPeriod
                        );
            }
    );


    updateSummary();


    PerformanceTimer.stopMillis(
            "Apply Report Filters",
            performanceStart
    );


    if (
            filteredResults.isEmpty()
                    && !allResults.isEmpty()
    ) {

        showMessage(
                "No KPI results match the selected evaluation period."
        );

    } else {

        hideMessage();
    }
}


    @FXML
    private void handleClearFilter() {

        periodFilterComboBox
                .getSelectionModel()
                .selectFirst();

        applyFilter();
    }


    // =========================================================
    // LOAD DATA
    // =========================================================

   private void loadReportData() {

    if (
            currentEmployee == null
                    || currentEmployee.getUserId() == null
                    || currentEmployee.getUserId().isBlank()
    ) {

        showMessage(
                "Unable to identify the current employee."
        );

        return;
    }


    if (
            currentEmployee.getRoleId() != 3
    ) {

        showMessage(
                "An employee account is required to view this report."
        );

        return;
    }


    long performanceStart =
            PerformanceTimer.start();


    reportLoading =
            true;


    Task<List<KpiResult>> task =
            new Task<>() {

                @Override
                protected List<KpiResult> call()
                        throws Exception {

                    return kpiService
                            .getEmployeeResults(
                                    currentEmployee
                                            .getUserId()
                            );
                }
            };


    task.setOnSucceeded(
            event -> {

                PerformanceTimer.stopMillis(
                        "Load Performance Reports",
                        performanceStart
                );


                reportLoading =
                        false;


                List<KpiResult> results =
                        task.getValue();


                allResults.clear();


                if (results != null) {

                    allResults.addAll(
                            results
                    );
                }


                allResults.sort(
                        Comparator.comparing(
                                KpiResult::getCalculatedAt,
                                Comparator.nullsLast(
                                        Comparator.reverseOrder()
                                )
                        )
                );


                populatePeriodFilter();

                applyFilter();

                updateTrendChart();


                if (allResults.isEmpty()) {

                    showMessage(
                            "No KPI report data is available yet."
                    );

                } else {

                    hideMessage();
                }
            }
    );


    task.setOnFailed(
            event -> {

                PerformanceTimer.stopMillis(
                        "Load Performance Reports - Failed",
                        performanceStart
                );


                reportLoading =
                        false;


                Throwable error =
                        task.getException();


                if (error != null) {
                    error.printStackTrace();
                }


                allResults.clear();

                updateSummary();

                updateTrendChart();


                showMessage(
                        error == null
                                ? "Unable to load your performance reports."
                                : error.getMessage()
                );
            }
    );


    Thread thread =
            new Thread(
                    task,
                    "employee-report-loader"
            );


    thread.setDaemon(
            true
    );


    thread.start();
}

    // =========================================================
    // SUMMARY
    // =========================================================

    private void updateSummary() {

        if (
                filteredResults == null
                        || filteredResults.isEmpty()
        ) {

            latestKpiLabel.setText(
                    "—"
            );

            latestStatusLabel.setText(
                    "—"
            );

            totalEvaluationsLabel.setText(
                    "0"
            );

            averageKpiLabel.setText(
                    "0.00%"
            );

            return;
        }


        List<KpiResult> visible =
                new ArrayList<>(
                        filteredResults
                );


        visible.sort(
                Comparator.comparing(
                        KpiResult::getCalculatedAt,
                        Comparator.nullsLast(
                                Comparator.reverseOrder()
                        )
                )
        );


        KpiResult latest =
                visible.get(0);


        latestKpiLabel.setText(
                String.format(
                        Locale.ENGLISH,
                        "%.2f%%",
                        latest.getOverallKpiScore()
                )
        );


        latestStatusLabel.setText(
                safe(
                        latest.getPerformanceStatus()
                )
        );


        totalEvaluationsLabel.setText(
                String.valueOf(
                        visible.size()
                )
        );


        double average =
                visible
                        .stream()
                        .mapToDouble(
                                KpiResult::getOverallKpiScore
                        )
                        .average()
                        .orElse(
                                0.0
                        );


        averageKpiLabel.setText(
                String.format(
                        Locale.ENGLISH,
                        "%.2f%%",
                        average
                )
        );
    }


    // =========================================================
    // KPI TREND
    // =========================================================

    private void updateTrendChart() {

        if (kpiTrendChart == null) {
            return;
        }


        kpiTrendChart
                .getData()
                .clear();


        List<KpiResult> ordered =
                new ArrayList<>(
                        allResults
                );


        ordered.sort(
                Comparator.comparing(
                        KpiResult::getEvaluationStartDate,
                        Comparator.nullsLast(
                                Comparator.naturalOrder()
                        )
                )
        );


        XYChart.Series<String, Number> series =
                new XYChart.Series<>();


        series.setName(
                "Overall KPI"
        );


        for (KpiResult result : ordered) {

            series
                    .getData()
                    .add(
                            new XYChart.Data<>(
                                    formatPeriodShort(
                                            result.getEvaluationStartDate(),
                                            result.getEvaluationEndDate()
                                    ),
                                    result.getOverallKpiScore()
                            )
                    );
        }


        if (!series.getData().isEmpty()) {

            kpiTrendChart
                    .getData()
                    .add(
                            series
                    );
        }
    }


    @FXML
    private void handleShowReportTable() {

        showReportTable();
    }


    private void showReportTable() {

        reportTableSection.setVisible(
                true
        );

        reportTableSection.setManaged(
                true
        );


        trendSection.setVisible(
                false
        );

        trendSection.setManaged(
                false
        );


        reportTableButton
                .getStyleClass()
                .removeAll(
                        "employee-button",
                        "employee-button-primary"
                );

        reportTableButton
                .getStyleClass()
                .add(
                        "employee-button-primary"
                );


        trendButton
                .getStyleClass()
                .removeAll(
                        "employee-button",
                        "employee-button-primary"
                );

        trendButton
                .getStyleClass()
                .add(
                        "employee-button"
                );
    }


    @FXML
    private void handleShowTrend() {

        updateTrendChart();


        reportTableSection.setVisible(
                false
        );

        reportTableSection.setManaged(
                false
        );


        trendSection.setVisible(
                true
        );

        trendSection.setManaged(
                true
        );


        reportTableButton
                .getStyleClass()
                .removeAll(
                        "employee-button",
                        "employee-button-primary"
                );

        reportTableButton
                .getStyleClass()
                .add(
                        "employee-button"
                );


        trendButton
                .getStyleClass()
                .removeAll(
                        "employee-button",
                        "employee-button-primary"
                );

        trendButton
                .getStyleClass()
                .add(
                        "employee-button-primary"
                );
    }


    // =========================================================
    // ROW -> DETAIL
    // =========================================================

    private void setupRowOpening() {

        reportTable.setRowFactory(
                table -> {

                    TableRow<KpiResult> row =
                            new TableRow<>();


                    row.setOnMouseClicked(
                            event -> {

                                if (
                                        !row.isEmpty()
                                                && event.getClickCount() == 1
                                ) {

                                    openReportDetail(
                                            row.getItem()
                                    );
                                }
                            }
                    );


                    return row;
                }
        );
    }


    private void openReportDetail(
            KpiResult result
    ) {

        if (
                result == null
                        || currentEmployee == null
        ) {

            return;
        }


        try {

            FXMLLoader loader =
                    new FXMLLoader(
                            getClass()
                                    .getResource(
                                            "/fxml/employee/employeeReportDetail.fxml"
                                    )
                    );


            Parent root =
                    loader.load();


            EmployeeReportDetailController controller =
                    loader.getController();


            Stage popupStage =
                    new Stage();


            controller.setReportData(
                    currentEmployee,
                    result,
                    popupStage
            );


            Scene scene =
                    new Scene(
                            root
                    );


            URL css =
                    getClass()
                            .getResource(
                                    "/css/app.css"
                            );


            if (css != null) {

                scene
                        .getStylesheets()
                        .add(
                                css.toExternalForm()
                        );
            }


            popupStage.setScene(
                    scene
            );


            popupStage.setTitle(
                    "My Performance Summary"
            );


            popupStage.initModality(
                    Modality.WINDOW_MODAL
            );


            popupStage.initOwner(
                    reportTable
                            .getScene()
                            .getWindow()
            );


            popupStage.setResizable(
                    false
            );


            popupStage.showAndWait();

        } catch (Exception error) {

            error.printStackTrace();

            showMessage(
                    "Unable to open the performance summary."
            );
        }
    }


    // =========================================================
    // EXPORT
    // =========================================================

    @FXML
    private void handleExportPdf() {

        FileChooser chooser =
                new FileChooser();


        chooser.setTitle(
                "Export My Performance Report"
        );


        chooser.setInitialFileName(
                "my-performance-report.pdf"
        );


        chooser
                .getExtensionFilters()
                .add(
                        new FileChooser.ExtensionFilter(
                                "PDF Document",
                                "*.pdf"
                        )
                );


        File destination =
                chooser.showSaveDialog(
                        reportTable
                                .getScene()
                                .getWindow()
                );


        if (destination == null) {
            return;
        }


        exportReport(
                destination,
                true
        );
    }


    @FXML
    private void handleExportExcel() {

        FileChooser chooser =
                new FileChooser();


        chooser.setTitle(
                "Export My Performance Report"
        );


        chooser.setInitialFileName(
                "my-performance-report.xlsx"
        );


        chooser
                .getExtensionFilters()
                .add(
                        new FileChooser.ExtensionFilter(
                                "Excel Workbook",
                                "*.xlsx"
                        )
                );


        File destination =
                chooser.showSaveDialog(
                        reportTable
                                .getScene()
                                .getWindow()
                );


        if (destination == null) {
            return;
        }


        exportReport(
                destination,
                false
        );
    }


   private void exportReport(
        File destination,
        boolean pdf
) {

    if (reportLoading) {

        showMessage(
                "Please wait until the report has finished loading."
        );

        return;
    }


    if (
            currentEmployee == null
                    || currentEmployee.getRoleId() != 3
    ) {

        showMessage(
                "An employee account is required."
        );

        return;
    }


    applyFilter();


    List<KpiResult> results =
            new ArrayList<>(
                    filteredResults
            );


    if (results.isEmpty()) {

        showMessage(
                "No report records are available to export."
        );

        return;
    }


    List<com.google.gson.JsonObject> rows =
            results
                    .stream()
                    .map(
                            result ->
                                    ReportExportService
                                            .record(
                                                    currentEmployee,
                                                    result
                                            )
                    )
                    .toList();


    List<String> metadata =
            List.of(
                    "Employee performance report",

                    "Employee: "
                            + safe(
                                    currentEmployee.getEmployeeId()
                            )
                            + " - "
                            + safe(
                                    currentEmployee.getFullName()
                            ),

                    "Department: "
                            + safe(
                                    currentEmployee.getDepartment()
                            ),

                    "Evaluation period filter: "
                            + String.valueOf(
                                    periodFilterComboBox.getValue()
                            ),

                    "Generated: "
                            + OffsetDateTime.now(),

                    "Scope: authenticated employee's own performance records."
            );


    // =====================================================
    // START PERFORMANCE TIMER
    // =====================================================

    long performanceStart =
            PerformanceTimer.start();


    System.out.println(
            pdf
                    ? "[PERFORMANCE] Starting PDF export..."
                    : "[PERFORMANCE] Starting Excel export..."
    );


    Task<Void> task =
            new Task<>() {

                @Override
                protected Void call()
                        throws Exception {

                    ReportExportService.write(
                            destination.toPath(),
                            rows,
                            metadata,
                            pdf
                    );


                    return null;
                }
            };


    // =====================================================
    // SUCCESS
    // =====================================================

    task.setOnSucceeded(
            event -> {

                double elapsedMs =
                        PerformanceTimer.stopMillis(
                                pdf
                                        ? "Export PDF"
                                        : "Export Excel",
                                performanceStart
                        );


                showMessage(
                        pdf
                                ? "PDF report exported successfully."
                                : "Excel report exported successfully."
                );


                System.out.println(
                        "[REPORT EXPORT] "
                                + (
                                pdf
                                        ? "PDF"
                                        : "Excel"
                        )
                                + " exported successfully."
                );


                System.out.println(
                        "[REPORT EXPORT] File: "
                                + destination.getAbsolutePath()
                );


                System.out.printf(
                        "[REPORT EXPORT] Time: %.2f ms%n",
                        elapsedMs
                );
            }
    );


    // =====================================================
    // FAILED
    // =====================================================

    task.setOnFailed(
            event -> {

                PerformanceTimer.stopMillis(
                        pdf
                                ? "Export PDF - Failed"
                                : "Export Excel - Failed",
                        performanceStart
                );


                Throwable error =
                        task.getException();


                if (error != null) {

                    System.err.println(
                            "========================================"
                    );

                    System.err.println(
                            pdf
                                    ? "[PDF EXPORT ERROR]"
                                    : "[EXCEL EXPORT ERROR]"
                    );


                    error.printStackTrace();


                    System.err.println(
                            "========================================"
                    );
                }


                showMessage(
                        error == null
                                ? "Unable to export the report."
                                : error.getMessage()
                );
            }
    );


    Thread thread =
            new Thread(
                    task,
                    pdf
                            ? "employee-report-pdf-exporter"
                            : "employee-report-excel-exporter"
            );


    thread.setDaemon(
            true
    );


    thread.start();
}

    // =========================================================
    // REFRESH
    // =========================================================

    @FXML
    private void handleRefresh() {

        loadReportData();
    }


    // =========================================================
    // NAVIGATION
    // =========================================================

    @FXML
    private void handleHome(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeeHome.fxml"
        );
    }


    @FXML
    private void handleTasks(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeeTask.fxml"
        );
    }


    @FXML
    private void handleAttendance(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeeAttendance.fxml"
        );
    }


    @FXML
    private void handlePerformance(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeePerformance.fxml"
        );
    }


    @FXML
    private void handleReports() {

        // Current page.
    }


    @FXML
    private void handleAnonymousReport(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeeAnonymousReport.fxml"
        );
    }


    @FXML
    private void handleProfile(
            ActionEvent event
    ) {

        navigate(
                event,
                "/fxml/employee/employeeProfile.fxml"
        );
    }


    @FXML
    private void handleLogout(
            ActionEvent event
    ) {

        SessionManager.clearSession();

        navigate(
                event,
                "/fxml/auth/login.fxml"
        );
    }


    private void navigate(
            ActionEvent event,
            String path
    ) {

        try {

            Stage stage =
                    (Stage) ((Node) event.getSource())
                            .getScene()
                            .getWindow();


            NavigationManager.navigate(
                    stage,
                    path
            );

        } catch (Exception error) {

            error.printStackTrace();

            showMessage(
                    "Unable to open the selected page."
            );
        }
    }


    // =========================================================
    // HELPERS
    // =========================================================

    private String formatPeriod(
            LocalDate start,
            LocalDate end
    ) {

        if (
                start == null
                        || end == null
        ) {

            return "-";
        }


        return start.format(
                DATE_FORMATTER
        )
                + " - "
                + end.format(
                DATE_FORMATTER
        );
    }


    private String formatPeriodShort(
            LocalDate start,
            LocalDate end
    ) {

        if (start == null) {
            return "-";
        }


        if (end == null) {

            return start.format(
                    DateTimeFormatter.ofPattern(
                            "dd MMM",
                            Locale.ENGLISH
                    )
            );
        }


        return start.format(
                DateTimeFormatter.ofPattern(
                        "dd MMM",
                        Locale.ENGLISH
                )
        )
                + " - "
                + end.format(
                DateTimeFormatter.ofPattern(
                        "dd MMM",
                        Locale.ENGLISH
                )
        );
    }


    private String safe(
            String value
    ) {

        return value == null
                || value.isBlank()
                ? "-"
                : value;
    }


    private void showMessage(
            String message
    ) {

        messageLabel.setText(
                message
        );

        messageLabel.setVisible(
                true
        );

        messageLabel.setManaged(
                true
        );
    }


    private void hideMessage() {

        messageLabel.setText(
                ""
        );

        messageLabel.setVisible(
                false
        );

        messageLabel.setManaged(
                false
        );
    }
}