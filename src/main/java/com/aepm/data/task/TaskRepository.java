package com.aepm.data.task;

import com.aepm.config.AppConfig;
import com.aepm.data.supabase.SupabaseClient;
import com.aepm.model.Task;

import org.json.JSONArray;
import org.json.JSONObject;

import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import java.time.OffsetDateTime;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

public class TaskRepository {

    private final SupabaseClient supabaseClient =
            SupabaseClient.getInstance();


    // =========================================================
    // CREATE TASK
    // =========================================================

    public UUID createTask(
            Task task,
            String accessToken
    ) throws Exception {

        JSONObject body =
                new JSONObject();


        body.put(
                "task_title",
                task.getTaskTitle()
        );


        body.put(
                "task_description",
                task.getTaskDescription() == null
                        ? JSONObject.NULL
                        : task.getTaskDescription()
        );


        body.put(
                "category_id",
                task.getCategoryId() == null
                        ? JSONObject.NULL
                        : task.getCategoryId()
        );


        body.put(
                "assigned_employee_id",
                task.getAssignedEmployeeId() == null
                        ? JSONObject.NULL
                        : task.getAssignedEmployeeId().toString()
        );

        body.put(
        "assignment_type",
        task.getAssignedEmployeeId() == null
                ? "TEAM"
                : "INDIVIDUAL"
        );


        body.put(
                "assigned_by",
                task.getAssignedBy() == null
                        ? JSONObject.NULL
                        : task.getAssignedBy().toString()
        );


        body.put(
                "priority",
                task.getPriority()
        );


        body.put(
                "difficulty_level",
                task.getDifficultyLevel()
        );


        body.put(
                "task_status",
                task.getTaskStatus()
        );


        body.put(
                "progress",
                task.getProgress()
        );


        body.put(
                "due_date",
                task.getDueDate() == null
                        ? JSONObject.NULL
                        : task.getDueDate().toString()
        );


        body.put(
                "completion_criteria",
                task.getCompletionCriteria() == null
                        ? JSONObject.NULL
                        : task.getCompletionCriteria()
        );


        body.put(
                "created_by",
                task.getCreatedBy() == null
                        ? JSONObject.NULL
                        : task.getCreatedBy().toString()
        );


        String url =
                AppConfig.REST_URL
                        + "/task_tbl";


        HttpRequest request =
                supabaseClient
                        .createAuthenticatedRequest(
                                url,
                                accessToken
                        )
                        .header(
                                "Prefer",
                                "return=representation"
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        body.toString()
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        validateResponse(
                response,
                "Unable to create task"
        );

        JSONArray createdRows = new JSONArray(response.body());

        if (createdRows.isEmpty()) {
                throw new IllegalStateException(
                        "Task was not created or access was denied."
                );
                }

                JSONObject createdTask = createdRows.getJSONObject(0);

                UUID createdTaskId = UUID.fromString(
                createdTask.getString("task_id")
        );

        return createdTaskId;
    }


    // =========================================================
    // GET ALL TASKS
    // =========================================================

    public List<Task> getAllTasks(
            String accessToken
    ) throws Exception {

        String url =
                AppConfig.REST_URL
                        + "/task_tbl"
                        + "?select=*"
                        + "&order=created_at.desc";


        HttpRequest request =
                supabaseClient
                        .createAuthenticatedRequest(
                                url,
                                accessToken
                        )
                        .GET()
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        validateResponse(
                response,
                "Unable to load tasks"
        );


        return mapTaskList(
                response.body()
        );
    }


    // =========================================================
    // GET TASKS BY EMPLOYEE
    // =========================================================

    public List<Task> getTasksByEmployee(
                UUID employeeId,
                String accessToken
        ) throws Exception {
        if (employeeId == null) {
                throw new IllegalArgumentException("Employee ID is required.");
        }

        String individualUrl = AppConfig.REST_URL
                + "/task_tbl?select=*"
                + "&assigned_employee_id=eq." + employeeId
                + "&order=created_at.desc";

        HttpResponse<String> individualResponse =
                supabaseClient.getHttpClient().send(
                        supabaseClient.createAuthenticatedRequest(
                        individualUrl, accessToken
                        ).GET().build(),
                        HttpResponse.BodyHandlers.ofString()
                );

        validateResponse(
                individualResponse, "Unable to load employee tasks"
        );

        java.util.Map<UUID, Task> tasks =
                new java.util.LinkedHashMap<>();

        for (Task task : mapTaskList(individualResponse.body())) {
                tasks.put(task.getTaskId(), task);
        }

        String teamUrl = AppConfig.REST_URL
                + "/task_assignment_tbl?select=*,task_tbl!inner(*)"
                + "&employee_id=eq." + employeeId
                + "&task_tbl.assignment_type=eq.TEAM"
                + "&order=created_at.desc";

        HttpResponse<String> teamResponse =
                supabaseClient.getHttpClient().send(
                        supabaseClient.createAuthenticatedRequest(
                        teamUrl, accessToken
                        ).GET().build(),
                        HttpResponse.BodyHandlers.ofString()
                );

        validateResponse(
                teamResponse, "Unable to load assigned team tasks"
        );

        JSONArray assignments = new JSONArray(teamResponse.body());

        for (int i = 0; i < assignments.length(); i++) {
                JSONObject member = assignments.getJSONObject(i);
                JSONObject master = member.optJSONObject("task_tbl");

                if (master == null) {
                continue;
                }

                JSONObject personalTask = new JSONObject(master.toString());

                personalTask.put("due_date", member.opt("due_date"));
                personalTask.put(
                "progress", member.optInt("individual_progress", 0)
                );
                personalTask.put(
                "acceptance_date", member.opt("accepted_at")
                );
                personalTask.put(
                "completion_date", member.opt("completed_at")
                );

                if (!"Cancelled".equalsIgnoreCase(
                        master.optString("task_status", ""))) {
                personalTask.put(
                        "task_status",
                        member.optString("assignment_status", "Pending")
                );
                }

                Task task = mapTask(personalTask);
                tasks.put(task.getTaskId(), task);
        }

        return new ArrayList<>(tasks.values());
   }


// =========================================================
// GET TASK BY ID
// =========================================================

public Task getTaskById(
        UUID taskId,
        String accessToken
) throws Exception {

    String url = AppConfig.REST_URL
            + "/task_tbl"
            + "?select=*"
            + "&task_id=eq." + taskId
            + "&limit=1";

    HttpRequest request = supabaseClient
            .createAuthenticatedRequest(url, accessToken)
            .GET()
            .build();

    HttpResponse<String> response = supabaseClient
            .getHttpClient()
            .send(
                    request,
                    HttpResponse.BodyHandlers.ofString()
            );

    validateResponse(
            response,
            "Unable to load task details"
    );

    JSONArray rows = new JSONArray(response.body());

    if (rows.isEmpty()) {
        throw new IllegalStateException(
                "Task not found or access denied."
        );
    }

    return mapTask(rows.getJSONObject(0));
}

    // =========================================================
    // UPDATE TASK STATUS
    // =========================================================

    public void updateTaskStatus(
                UUID taskId,
                String status,
                String accessToken
        ) throws Exception {

        // Group Task: Accept / Start updates only the current member.
        if ("Accepted".equals(status) || "In Progress".equals(status)) {

                Task currentTask = getTaskById(taskId, accessToken);

                if (currentTask != null
                        && currentTask.getAssignedEmployeeId() == null) {

                JSONObject payload = new JSONObject()
                        .put("p_task_id", taskId.toString())
                        .put("p_status", status);

                HttpRequest memberRequest = supabaseClient
                        .createAuthenticatedRequest(
                                AppConfig.REST_URL
                                        + "/rpc/aepm_set_my_team_task_status",
                                accessToken
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        payload.toString()
                                )
                        )
                        .build();

                HttpResponse<String> memberResponse = supabaseClient
                        .getHttpClient()
                        .send(
                                memberRequest,
                                HttpResponse.BodyHandlers.ofString()
                        );

                validateResponse(
                        memberResponse,
                        "Unable to update your team assignment"
                );

                // Do not continue to update the shared task.
                return;
                }
        }

        // Preserve the original task-status update path.
        JSONObject body = new JSONObject();

        body.put("task_status", status);
        body.put("updated_at", OffsetDateTime.now().toString());

        if ("Accepted".equals(status)) {
                body.put(
                        "acceptance_date",
                        OffsetDateTime.now().toString()
                );
        }

        if ("Completed".equals(status)) {
                body.put(
                        "completion_date",
                        OffsetDateTime.now().toString()
                );
                body.put("progress", 100);
        }

        String url = AppConfig.REST_URL
                + "/task_tbl"
                + "?task_id=eq."
                + taskId;

        HttpRequest request = supabaseClient
                .createAuthenticatedRequest(url, accessToken)
                .header("Prefer", "return=representation")
                .method(
                        "PATCH",
                        HttpRequest.BodyPublishers.ofString(
                                body.toString()
                        )
                )
                .build();

        HttpResponse<String> response = supabaseClient
                .getHttpClient()
                .send(
                        request,
                        HttpResponse.BodyHandlers.ofString()
                );

        validateResponse(
                response,
                "Unable to update task status"
        );

        if (new JSONArray(response.body()).isEmpty()) {
                throw new IllegalStateException(
                        "Task status was not updated. "
                                + "Please check task permissions or RLS policies."
                );
        }
    }


    // =========================================================
    // UPDATE TASK PROGRESS
    // =========================================================

    public void updateTaskProgress(
            UUID taskId,
            double progress,
            String accessToken
    ) throws Exception {

        JSONObject body =
                new JSONObject();


        body.put(
                "progress",
                progress
        );


        body.put(
                "updated_at",
                OffsetDateTime.now().toString()
        );


        if (progress >= 100) {

            body.put(
                    "progress",
                    100
            );


            body.put(
                    "task_status",
                    "Completed"
            );


            body.put(
                    "completion_date",
                    OffsetDateTime.now().toString()
            );

        } else if (progress > 0) {

            body.put(
                    "task_status",
                    "In Progress"
            );
        }


        String url =
                AppConfig.REST_URL
                        + "/task_tbl"
                        + "?task_id=eq."
                        + taskId;


        HttpRequest request =
                supabaseClient
                        .createAuthenticatedRequest(
                                url,
                                accessToken
                        )
                        .header(
                                "Prefer",
                                "return=representation"
                        )
                        .method(
                                "PATCH",
                                HttpRequest.BodyPublishers.ofString(
                                        body.toString()
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        validateResponse(
                response,
                "Unable to update task progress"
        );

        if (new JSONArray(response.body()).isEmpty()) {
                throw new IllegalStateException(
                        "Task progress was not updated. " +
                        "Please check task permissions or RLS policies."
                );
        }
    }


    // =========================================================
    // UPDATE TASK INFORMATION
    // =========================================================

   // =========================================================
// UPDATE TASK INFORMATION
// =========================================================

public void updateTask(
        Task task,
        String accessToken
) throws Exception {

    JSONObject body =
            new JSONObject();


    body.put(
            "task_title",
            task.getTaskTitle()
    );


    body.put(
            "task_description",
            task.getTaskDescription() == null
                    ? JSONObject.NULL
                    : task.getTaskDescription()
    );

    body.put(
        "category_id",
        task.getCategoryId() == null
                ? JSONObject.NULL
                : task.getCategoryId()
    );


    body.put(
            "priority",
            task.getPriority()
    );


    body.put(
            "difficulty_level",
            task.getDifficultyLevel()
    );


    body.put(
            "due_date",
            task.getDueDate() == null
                    ? JSONObject.NULL
                    : task.getDueDate().toString()
    );


    body.put(
            "completion_criteria",
            task.getCompletionCriteria() == null
                    ? JSONObject.NULL
                    : task.getCompletionCriteria()
    );


    body.put(
            "updated_at",
            OffsetDateTime.now().toString()
    );


    String url =
            AppConfig.REST_URL
                    + "/task_tbl"
                    + "?task_id=eq."
                    + task.getTaskId();


    HttpRequest request =
            supabaseClient
                    .createAuthenticatedRequest(
                            url,
                            accessToken
                    )

                    // IMPORTANT:
                    // ask Supabase to return updated row
                    .header(
                            "Prefer",
                            "return=representation"
                    )

                    .method(
                            "PATCH",
                            HttpRequest.BodyPublishers.ofString(
                                    body.toString()
                            )
                    )
                    .build();


    HttpResponse<String> response =
            supabaseClient
                    .getHttpClient()
                    .send(
                            request,
                            HttpResponse.BodyHandlers.ofString()
                    );


    System.out.println(
            "UPDATE TASK STATUS: "
                    + response.statusCode()
    );


    System.out.println(
            "UPDATE TASK RESPONSE: "
                    + response.body()
    );


    if (
            response.statusCode() < 200
                    || response.statusCode() >= 300
    ) {

        throw new RuntimeException(
                "Unable to update task: "
                        + response.body()
        );
    }


    // =====================================================
    // IMPORTANT
    // Supabase returns [] if no row was actually updated
    // =====================================================

    JSONArray updatedRows =
            new JSONArray(
                    response.body()
            );


    if (updatedRows.isEmpty()) {

        throw new RuntimeException(
                "Task was not updated. "
                        + "Please check the Manager UPDATE RLS policy."
        );
    }
}

    // =========================================================
    // CANCEL TASK
    // =========================================================

    public void cancelTask(
            UUID taskId,
            String accessToken
    ) throws Exception {
        if (taskId == null) {
            throw new IllegalArgumentException("Task ID is required.");
        }

        JSONObject body = new JSONObject();
        body.put("task_status", "Cancelled");
        body.put("updated_at", OffsetDateTime.now().toString());

        String url = AppConfig.REST_URL
                + "/task_tbl?task_id=eq." + taskId;

        HttpRequest request = supabaseClient
                .createAuthenticatedRequest(url, accessToken)
                .header("Prefer", "return=representation")
                .method("PATCH", HttpRequest.BodyPublishers.ofString(body.toString()))
                .build();

        HttpResponse<String> response = supabaseClient.getHttpClient()
                .send(request, HttpResponse.BodyHandlers.ofString());

        validateResponse(response, "Unable to cancel task");

        JSONArray rows = new JSONArray(response.body());
        if (rows.length() != 1
                || !taskId.toString().equals(rows.getJSONObject(0).optString("task_id"))
                || !"Cancelled".equals(rows.getJSONObject(0).optString("task_status"))) {
            throw new IllegalStateException(
                    "Task was not cancelled. Please check task permissions or RLS policies."
            );
        }
        // Cancellation notifications are inserted atomically by the database trigger.
    }


    // =========================================================
    // MAP TASK LIST
    // =========================================================

    private List<Task> mapTaskList(
            String body
    ) {

        JSONArray array =
                new JSONArray(
                        body
                );


        List<Task> tasks =
                new ArrayList<>();


        for (
                int i = 0;
                i < array.length();
                i++
        ) {

            tasks.add(
                    mapTask(
                            array.getJSONObject(i)
                    )
            );
        }


        return tasks;
    }


    // =========================================================
    // MAP JSON -> TASK
    // =========================================================

    private Task mapTask(
            JSONObject json
    ) {

        Task task =
                new Task();


        task.setTaskId(
                UUID.fromString(
                        json.getString(
                                "task_id"
                        )
                )
        );


        task.setTaskTitle(
                json.optString(
                        "task_title",
                        ""
                )
        );


        task.setTaskDescription(
                getNullableString(
                        json,
                        "task_description"
                )
        );


        if (
                json.has("category_id")
                        && !json.isNull("category_id")
        ) {

            task.setCategoryId(
                    json.getLong(
                            "category_id"
                    )
            );
        }


        task.setAssignedEmployeeId(
                getNullableUUID(
                        json,
                        "assigned_employee_id"
                )
        );


        task.setAssignedBy(
                getNullableUUID(
                        json,
                        "assigned_by"
                )
        );


        task.setPriority(
                json.optString(
                        "priority",
                        "Medium"
                )
        );


        task.setDifficultyLevel(
                json.optString(
                        "difficulty_level",
                        "Medium"
                )
        );


        task.setTaskStatus(
                json.optString(
                        "task_status",
                        "Pending"
                )
        );


        task.setProgress(
                json.optDouble(
                        "progress",
                        0
                )
        );


        task.setAssignedDate(
                getNullableDateTime(
                        json,
                        "assigned_date"
                )
        );


        task.setDueDate(
                getNullableDateTime(
                        json,
                        "due_date"
                )
        );


        task.setAcceptanceDate(
                getNullableDateTime(
                        json,
                        "acceptance_date"
                )
        );


        task.setCompletionDate(
                getNullableDateTime(
                        json,
                        "completion_date"
                )
        );


        task.setCompletionCriteria(
                getNullableString(
                        json,
                        "completion_criteria"
                )
        );


        task.setCreatedBy(
                getNullableUUID(
                        json,
                        "created_by"
                )
        );


        task.setCreatedAt(
                getNullableDateTime(
                        json,
                        "created_at"
                )
        );


        task.setUpdatedAt(
                getNullableDateTime(
                        json,
                        "updated_at"
                )
        );


        return task;
    }


    // =========================================================
    // RESPONSE VALIDATION
    // =========================================================

    private void validateResponse(
            HttpResponse<String> response,
            String message
    ) {

        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new RuntimeException(
                    message
                            + ": "
                            + response.body()
            );
        }
    }


    // =========================================================
    // HELPERS
    // =========================================================

    private String getNullableString(
            JSONObject json,
            String key
    ) {

        if (
                json.has(key)
                        && !json.isNull(key)
        ) {

            return json.getString(
                    key
            );
        }


        return null;
    }


    private UUID getNullableUUID(
            JSONObject json,
            String key
    ) {

        if (
                json.has(key)
                        && !json.isNull(key)
        ) {

            String value =
                    json.getString(
                            key
                    );


            if (
                    value != null
                            && !value.isBlank()
            ) {

                return UUID.fromString(
                        value
                );
            }
        }


        return null;
    }


    private OffsetDateTime getNullableDateTime(
            JSONObject json,
            String key
    ) {

        if (
                json.has(key)
                        && !json.isNull(key)
        ) {

            String value =
                    json.getString(
                            key
                    );


            if (
                    value != null
                            && !value.isBlank()
            ) {

                return OffsetDateTime.parse(
                        value
                );
            }
        }


        return null;
    }


    public List<Task> getTeamTasksByEmployee(
                UUID employeeId,
                String accessToken
        ) throws Exception {

        String assignmentUrl =
                AppConfig.REST_URL
                        + "/task_assignment_tbl"
                        + "?select=task_id"
                        + "&employee_id=eq."
                        + employeeId;


        HttpRequest assignmentRequest =
                supabaseClient
                        .createAuthenticatedRequest(
                                assignmentUrl,
                                accessToken
                        )
                        .GET()
                        .build();


        HttpResponse<String> assignmentResponse =
                supabaseClient
                        .getHttpClient()
                        .send(
                                assignmentRequest,
                                HttpResponse.BodyHandlers.ofString()
                        );


        validateResponse(
                assignmentResponse,
                "Unable to load task assignments"
        );


        JSONArray assignments =
                new JSONArray(
                        assignmentResponse.body()
                );


        List<Task> result =
                new ArrayList<>();


        for (
                int i = 0;
                i < assignments.length();
                i++
        ) {

                String taskId =
                        assignments
                                .getJSONObject(i)
                                .optString(
                                        "task_id",
                                        null
                                );

                if (
                        taskId == null
                                || taskId.isBlank()
                ) {
                continue;
                }


                Task task =
                        getTaskById(
                                UUID.fromString(
                                        taskId
                                ),
                                accessToken
                        );


                if (task != null) {
                result.add(
                        task
                );
                }
        }


        return result;
        }
}