package com.aepm.ui.auth;

import com.aepm.logic.auth.AuthService;

import com.aepm.model.Role;
import com.aepm.model.User;

import com.aepm.ui.components.UIHelper;
import com.aepm.ui.navigation.NavigationManager;

import javafx.concurrent.Task;

import javafx.fxml.FXML;

import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ProgressIndicator;
import javafx.scene.control.TextField;
import com.aepm.util.PerformanceTimer;
import javafx.stage.Stage;
import com.aepm.logic.deadline.DeadlineEscalationScheduler;
import com.aepm.util.PerformanceTimer;
import com.aepm.util.SessionManager;

public class LoginController {

    @FXML
    private TextField emailField;

    @FXML
    private PasswordField passwordField;

    @FXML
    private Label errorLabel;

    @FXML
    private Button loginButton;

    @FXML
    private ProgressIndicator loadingIndicator;


    private final AuthService authService =
            new AuthService();


    @FXML
    public void initialize() {

        UIHelper.hideMessage(
                errorLabel
        );

        loadingIndicator.setVisible(
                false
        );

        loadingIndicator.setManaged(
                false
        );
    }


    @FXML
private void handleLogin() {

    String email =
            emailField
                    .getText()
                    .trim();

    String password =
            passwordField
                    .getText();


    String validationMessage =
            authService
                    .validateLoginInput(
                            email,
                            password
                    );


    if (validationMessage != null) {

        UIHelper.showError(
                errorLabel,
                validationMessage
        );

        return;
    }


    // =========================================================
    // PERFORMANCE TIMER START
    // =========================================================

    long performanceStart =
            PerformanceTimer.start();


    UIHelper.hideMessage(
            errorLabel
    );


    setLoading(
            true
    );


    Task<User> loginTask =
            new Task<>() {

                @Override
                protected User call()
                        throws Exception {

                    return authService.login(
                            email,
                            password
                    );
                }
            };


    // =========================================================
    // SUCCESS
    // =========================================================

    loginTask.setOnSucceeded(
            event -> {

                setLoading(
                        false
                );


                User user =
                        loginTask.getValue();


                try {

                    navigateByRole(
                            user
                    );


                    // =================================================
                    // TIMER STOPS AFTER ROLE PAGE NAVIGATION
                    // =================================================

                    PerformanceTimer.stopMillis(
                            "Login",
                            performanceStart
                    );


                    DeadlineEscalationScheduler
                            .getInstance()
                            .stop();


                    System.out.println(
                            "[Deadline Scheduler] Automatic processing is handled by Supabase."
                    );

                } catch (Exception e) {

                    PerformanceTimer.stopMillis(
                            "Login - Navigation Failed",
                            performanceStart
                    );

                    throw e;
                }
            }
    );


    // =========================================================
    // FAILED
    // =========================================================

    loginTask.setOnFailed(
            event -> {

                setLoading(
                        false
                );


                PerformanceTimer.stopMillis(
                        "Login - Failed",
                        performanceStart
                );


                Throwable exception =
                        loginTask
                                .getException();


                if (exception != null) {

                    System.err.println(
                            "========================================"
                    );

                    System.err.println(
                            "[LOGIN ERROR]"
                    );

                    exception.printStackTrace();

                    System.err.println(
                            "========================================"
                    );
                }


                String message;


                if (exception == null) {

                    message =
                            "Login failed.";

                } else if (
                        exception.getMessage() == null
                                || exception
                                .getMessage()
                                .isBlank()
                ) {

                    message =
                            exception
                                    .getClass()
                                    .getSimpleName();

                } else {

                    message =
                            exception.getMessage();
                }


                UIHelper.showError(
                        errorLabel,
                        message
                );
            }
    );


    Thread thread =
            new Thread(
                    loginTask,
                    "login-task"
            );


    thread.setDaemon(
            true
    );


    thread.start();
}

    private void navigateByRole(User user) {

        Stage stage = (Stage) loginButton
                .getScene()
                .getWindow();

        Role role = user.getRole();

        switch (role) {

                case ADMINISTRATOR -> {

                        NavigationManager.navigate(
                                stage,
                                "/fxml/admin/adminHome.fxml"
                        );
                }

                case MANAGER -> {

                        NavigationManager.navigate(
                                stage,
                                "/fxml/manager/managerHome.fxml"
                        );
                }

                case EMPLOYEE -> {

                        NavigationManager.navigate(
                                stage,
                                "/fxml/employee/employeeHome.fxml"
                        );
                }
        }
    }


    private void setLoading(
            boolean loading
    ) {

        loginButton.setDisable(
                loading
        );


        emailField.setDisable(
                loading
        );


        passwordField.setDisable(
                loading
        );


        loadingIndicator.setVisible(
                loading
        );


        loadingIndicator.setManaged(
                loading
        );


        loginButton.setText(
                loading
                        ? "Signing In..."
                        : "Sign In"
        );
    }

    @FXML
    private void goToRegister() {

        Stage stage =
            (Stage) loginButton
                    .getScene()
                    .getWindow();

        NavigationManager.navigate(
            stage,
            "/fxml/auth/register.fxml"
        );
    }
}